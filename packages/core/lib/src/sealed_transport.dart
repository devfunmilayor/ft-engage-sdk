import 'dart:typed_data';
import 'dart:convert';

import 'chat/chat_api.dart';
import 'envelope.dart';
import 'seal_policy.dart';
import 'transport.dart';

/// Seals every call to [endpoint]. A success that is not sealed is refused.
/// Plain calls are made only when the server has no key and [policy] does not
/// require sealing.
class SealedTransport implements Transport, ReadTransport {
  SealedTransport(
    this.inner, {
    required this.endpoint,
    DateTime Function()? clock,
    this.policy = const SealPolicy(),
  }) : _clock = clock ?? DateTime.now;

  final Transport inner;
  final Uri endpoint;
  final SealPolicy policy;
  final DateTime Function() _clock;
  Future<_Key?>? _key;

  ReadTransport get _reader => inner as ReadTransport;

  /// [plain] sends the call unsealed, for methods the inner transport lacks.
  Future<TransportResponse> sealed(
    String method,
    Uri url,
    Map<String, String> headers,
    String? body, {
    Future<TransportResponse> Function()? plain,
  }) => _mine(url)
      ? _send(method, url, headers, body, plain: plain)
      : plain != null
      ? plain()
      : method == 'GET'
      ? _reader.get(url, headers)
      : inner.post(url, headers, body ?? '');

  Uri _at(String path) => endpoint.replace(
    path: '${endpoint.path.replaceAll(RegExp(r'/+$'), '')}$path',
  );

  Future<_Key?> _load() async {
    final res = await _reader.get(_at('/v1/envelope/key'), const {});
    if (res.status == 404) {
      if (policy.required) throw const TransportException('envelope_required');
      return null;
    }
    if (res.status != 200) throw const TransportException('envelope_key');
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    final server = j['now'] as int?;
    final publicKey = Uint8List.fromList(
      base64.decode(j['publicKey'] as String),
    );
    policy.checkKey(publicKey);
    return _Key(
      EnvelopeKey(j['kid'] as String, publicKey),
      server == null ? 0 : server - _clock().millisecondsSinceEpoch,
    );
  }

  Future<_Key?> _keyFor({bool fresh = false}) {
    if (fresh || _key == null) {
      _key = _load().catchError((Object e) {
        _key = null;
        throw e;
      });
    }
    return _key!;
  }

  bool _mine(Uri url) => url.host == endpoint.host && url.port == endpoint.port;

  Future<TransportResponse> _send(
    String method,
    Uri url,
    Map<String, String> headers,
    String? body, {
    bool retried = false,
    Future<TransportResponse> Function()? plain,
  }) async {
    final k = await _keyFor(fresh: retried);
    if (k == null) {
      if (plain != null) return plain();
      return method == 'GET'
          ? _reader.get(url, headers)
          : inner.post(url, headers, body ?? '');
    }
    final path = url.hasQuery ? '${url.path}?${url.query}' : url.path;
    final sealed = sealCall(
      k.key,
      method: method,
      path: path,
      headers: {
        for (final e in headers.entries)
          if (e.key.toLowerCase() != 'content-type')
            e.key.toLowerCase(): e.value,
      },
      body: body == null || body.isEmpty ? null : jsonDecode(body),
      nowMs: _clock().millisecondsSinceEpoch + k.skew,
    );
    final res = await inner.post(_at('/v1/x'), const {
      'content-type': 'application/json',
    }, jsonEncode(sealed.envelope));
    Map<String, dynamic> wire = const {};
    try {
      wire = jsonDecode(res.body) as Map<String, dynamic>;
    } on Object {
      wire = const {};
    }
    if (res.status != 200 || wire['ct'] == null || wire['iv'] == null) {
      final code = wire['error'];
      if (!retried && (code == 'stale_request' || code == 'invalid_envelope')) {
        return _send(method, url, headers, body, retried: true, plain: plain);
      }
      // Only the server holding the key can seal an answer, so a success that
      // is not sealed did not come from it.
      if (res.status >= 200 && res.status < 300) {
        throw const TransportException('unsealed_reply');
      }
      return res;
    }
    final answer = sealed.open(wire);
    final text = answer['x'] as String? ?? jsonEncode(answer['b'] ?? {});
    return TransportResponse((answer['s'] as num).toInt(), text);
  }

  @override
  Future<TransportResponse> post(
    Uri url,
    Map<String, String> headers,
    String body,
  ) => _mine(url)
      ? _send('POST', url, headers, body)
      : inner.post(url, headers, body);

  @override
  Future<TransportResponse> get(Uri url, Map<String, String> headers) =>
      _mine(url) ? _send('GET', url, headers, null) : _reader.get(url, headers);
}

class _Key {
  const _Key(this.key, this.skew);

  final EnvelopeKey key;
  final int skew;
}

class SealedChatHttp implements ProgressChatHttp {
  SealedChatHttp(this._plain, this._sealed);

  final ChatHttp _plain;
  final SealedTransport _sealed;

  @override
  Future<(int, String)> send(
    String method,
    Uri url,
    Map<String, String> headers, [
    String? body,
  ]) async {
    final r = await _sealed.sealed(
      method,
      url,
      headers,
      body,
      plain: method == 'GET' || method == 'POST'
          ? null
          : () async {
              final (status, text) = await _plain.send(
                method,
                url,
                headers,
                body,
              );
              return TransportResponse(status, text);
            },
    );
    return (r.status, r.body);
  }

  @override
  Future<int> put(Uri url, Map<String, String> headers, Uint8List bytes) =>
      _plain.put(url, headers, bytes);

  @override
  Future<int> putReporting(
    Uri url,
    Map<String, String> headers,
    Uint8List bytes,
    void Function(int sent) onSent,
  ) {
    final plain = _plain;
    return plain is ProgressChatHttp
        ? plain.putReporting(url, headers, bytes, onSent)
        : plain.put(url, headers, bytes);
  }
}
