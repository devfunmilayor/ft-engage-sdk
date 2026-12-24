import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:pointycastle/export.dart' as pc;
import 'package:stream_channel/stream_channel.dart';
import 'package:test/test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

final _served = base64.encode(
  (pc.ECDomainParameters('prime256v1').G * BigInt.from(7))!.getEncoded(false),
);
final _other = base64.encode(
  (pc.ECDomainParameters('prime256v1').G * BigInt.from(8))!.getEncoded(false),
);

/// Has a key (or not) and answers every other call with one unsealed reply.
class _Server implements Transport, ReadTransport {
  _Server(this.status, this.body, {this.keyStatus = 200});

  final int status;
  final String body;
  final int keyStatus;
  final log = <String>[];

  @override
  Future<TransportResponse> get(Uri url, Map<String, String> headers) async {
    log.add('GET ${url.path}');
    if (url.path != '/v1/envelope/key') return TransportResponse(status, body);
    return TransportResponse(
      keyStatus,
      jsonEncode({'kid': 'k', 'publicKey': _served}),
    );
  }

  @override
  Future<TransportResponse> post(
    Uri url,
    Map<String, String> headers,
    String _,
  ) async {
    log.add('POST ${url.path}');
    return TransportResponse(status, body);
  }
}

final _api = Uri.parse('https://api.example');
final _events = Uri.parse('https://api.example/v1/events');

SealedTransport _to(_Server s, [SealPolicy policy = const SealPolicy()]) =>
    SealedTransport(s, endpoint: _api, policy: policy);

Matcher _fails(String why) => throwsA(
  isA<TransportException>().having((e) => '$e', 'reason', contains(why)),
);

class _Raw with StreamChannelMixin<dynamic> implements WebSocketChannel {
  final incoming = StreamController<dynamic>();
  final sent = <dynamic>[];
  var closed = false;

  @override
  Stream<dynamic> get stream => incoming.stream;
  @override
  WebSocketSink get sink => _Sink(this);
  @override
  Future<void> get ready async {}
  @override
  String? get protocol => null;
  @override
  int? get closeCode => null;
  @override
  String? get closeReason => null;
}

class _Sink implements WebSocketSink {
  _Sink(this.raw);
  final _Raw raw;
  @override
  void add(dynamic data) => raw.sent.add(data);
  @override
  Future<void> close([int? code, String? reason]) async => raw.closed = true;
  @override
  void addError(Object error, [StackTrace? stackTrace]) {}
  @override
  Future<void> addStream(Stream<dynamic> stream) => stream.forEach(add);
  @override
  Future<void> get done async {}
}

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  test('a success that is not sealed is refused', () async {
    for (final (status, body) in [
      (200, '{"ok":true}'),
      (202, '{"accepted":1}'),
      (200, '<html>sign in</html>'),
      (200, ''),
    ]) {
      final t = _to(_Server(status, body));
      await expectLater(t.post(_events, const {}, '{}'), _fails('unsealed'));
    }
  });

  test('an unsealed error still arrives with its status', () async {
    for (final status in [404, 429, 502]) {
      final t = _to(_Server(status, '<html>no</html>'));
      expect((await t.post(_events, const {}, '{}')).status, status);
    }
  });

  test('when sealing is required a missing key sends nothing', () async {
    final s = _Server(200, '{}', keyStatus: 404);
    final t = _to(s, const SealPolicy(requireSealed: true));
    await expectLater(t.post(_events, const {}, '{}'), _fails('required'));
    await expectLater(t.post(_events, const {}, '{}'), _fails('required'));
    expect(s.log, ['GET /v1/envelope/key', 'GET /v1/envelope/key']);
  });

  test('only a pinned key is used, and a pin alone forbids plain', () async {
    final s = _Server(500, '{}');
    await expectLater(
      _to(
        s,
        SealPolicy(pinnedServerKeys: [_other]),
      ).post(_events, const {}, '{}'),
      _fails('not_pinned'),
    );
    expect(s.log, ['GET /v1/envelope/key']);
    final gone = _Server(200, '{}', keyStatus: 404);
    await expectLater(
      _to(
        gone,
        SealPolicy(pinnedServerKeys: [_served]),
      ).post(_events, const {}, '{}'),
      _fails('required'),
    );
    final ok = _to(
      _Server(500, '{}'),
      SealPolicy(pinnedServerKeys: [_other, _served]),
    );
    expect((await ok.post(_events, const {}, '{}')).status, 500);
  });

  test(
    'DELETE is sealed, and goes plain only to a server without a key',
    () async {
      var plain = 0;
      Future<TransportResponse> fallback() async {
        plain++;
        return const TransportResponse(204, '');
      }

      final sealing = _Server(500, '{}');
      await _to(
        sealing,
      ).sealed('DELETE', _events, const {}, null, plain: fallback);
      expect(sealing.log, ['GET /v1/envelope/key', 'POST /v1/x']);
      expect(plain, 0);
      await _to(
        _Server(500, '{}', keyStatus: 404),
      ).sealed('DELETE', _events, const {}, null, plain: fallback);
      expect(plain, 1);
    },
  );

  test(
    'a client told to require sealing wraps the transport it is given',
    () async {
      final s = _Server(200, '{}', keyStatus: 404);
      final client = await EngageClient.create(
        config: EngageConfig(
          publicKey: 'pk_test_abcdefghijklmnopqrstuvwx',
          endpoint: _api,
          seal: const SealPolicy(requireSealed: true),
        ),
        transport: s,
      );
      await client.track('open');
      await client.flush();
      expect(s.log.toSet(), {'GET /v1/envelope/key'});
    },
  );

  test('a required socket closes instead of running plain', () async {
    final raw = _Raw();
    final channel = SealedChannel(raw, () async => null, required: true);
    channel.sink.add('secret');
    await expectLater(channel.ready, throwsStateError);
    channel.sink.add('secret');
    await _settle();
    expect(raw.closed, isTrue);
    expect(raw.sent, isEmpty);
  });

  test('frames that arrive before the hello are not delivered', () async {
    final raw = _Raw();
    final got = <dynamic>[];
    SealedChannel(raw, () => Completer<Never>().future).stream.listen(got.add);
    raw.incoming.add('{"type":"next"}');
    await _settle();
    expect(got, isEmpty);
  });
}
