import 'dart:typed_data';
import 'dart:convert';

import 'chat/chat_api.dart';
import 'envelope.dart';
import 'transport.dart';

class SealedTransport implements Transport, ReadTransport {
  SealedTransport(
    this.inner, {
    required this.endpoint,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Transport inner;
  final Uri endpoint;
  final DateTime Function() _clock;
  Future<_Key?>? _key;

  ReadTransport get _reader => inner as ReadTransport;

  Future<TransportResponse> sealed(
    String method,
    Uri url,
    Map<String, String> headers,
    String? body,
  ) => _mine(url)
      ? _send(method, url, headers, body)
      : method == 'GET'
      ? _reader.get(url, headers)
      : inner.post(url, headers, body ?? '');

  Uri _at(String path) => endpoint.replace(
    path: '${endpoint.path.replaceAll(RegExp(r'/+$'), '')}$path',
  );

  Future<_Key?> _load() async {
    final res = await _reader.get(_at('/v1/envelope/key'), const {});
    if (res.status == 404) return null;
    if (res.status != 200) throw const TransportException('envelope_key');
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    final server = j['now'] as int?;
    return _Key(
      EnvelopeKey(
        j['kid'] as String,
        Uint8List.fromList(base64.decode(j['publicKey'] as String)),
      ),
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
  }) async {
    final k = await _keyFor(fresh: retried);
    if (k == null) {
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
    if (res.status != 200 || wire['ct'] == null) {
      final code = wire['error'];
      if (!retried && (code == 'stale_request' || code == 'invalid_envelope')) {
        return _send(method, url, headers, body, retried: true);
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

class SealedChatHttp implements ChatHttp {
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
    if (method != 'GET' && method != 'POST') {
      return _plain.send(method, url, headers, body);
    }
    final r = await _sealed.sealed(method, url, headers, body);
    return (r.status, r.body);
  }

  @override
  Future<int> put(Uri url, Map<String, String> headers, Uint8List bytes) =>
      _plain.put(url, headers, bytes);
}
