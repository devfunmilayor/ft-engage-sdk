import 'dart:convert';
import 'dart:typed_data';

import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:ft_engage_core/src/envelope.dart';
import 'package:pointycastle/export.dart' as pc;
import 'package:test/test.dart';

final _params = pc.ECDomainParameters('prime256v1');
const _kid = 'testkey000000001';

BigInt _int(List<int> b) =>
    b.fold(BigInt.zero, (a, x) => (a << 8) | BigInt.from(x));

class FakeServer implements Transport, ReadTransport {
  FakeServer({this.keyStatus = 200, this.staleOnce = false});

  final int keyStatus;
  bool staleOnce;
  final d = _int(List.filled(32, 7));
  final log = <String>[];
  final inner = <Map<String, dynamic>>[];

  @override
  Future<TransportResponse> get(Uri url, Map<String, String> headers) async {
    log.add('GET ${url.path}');
    if (url.path == '/v1/envelope/key') {
      if (keyStatus != 200) return TransportResponse(keyStatus, '{}');
      final pub = (_params.G * d)!.getEncoded(false);
      return TransportResponse(
        200,
        jsonEncode({
          'kid': _kid,
          'publicKey': base64.encode(pub),
          'now': DateTime.now().millisecondsSinceEpoch + 5000,
        }),
      );
    }
    inner.add({'plain': true, 'path': url.path});
    return const TransportResponse(202, '{"ok":true}');
  }

  @override
  Future<TransportResponse> post(
    Uri url,
    Map<String, String> headers,
    String body,
  ) async {
    log.add('POST ${url.path}');
    if (url.path != '/v1/x') {
      inner.add({'plain': true, 'path': url.path});
      return const TransportResponse(202, '{"ok":true}');
    }
    if (staleOnce) {
      staleOnce = false;
      return const TransportResponse(400, '{"error":"stale_request"}');
    }
    final sealed = jsonDecode(body) as Map<String, dynamic>;
    final epk = sealed['epk'] as String;
    final agreement = pc.ECDHBasicAgreement()
      ..init(pc.ECPrivateKey(d, _params));
    final peer = _params.curve.decodePoint(base64.decode(epk))!;
    final z = agreement.calculateAgreement(pc.ECPublicKey(peer, _params));
    final secret = Uint8List.fromList([
      for (var i = 31; i >= 0; i--) ((z >> (8 * i)) & BigInt.from(255)).toInt(),
    ]);
    final clear = gcmCrypt(
      false,
      deriveEnvelopeKey(secret, _kid, 'req'),
      base64.decode(sealed['iv'] as String),
      'ft-engage-envelope-v1|req|$_kid|$epk',
      Uint8List.fromList(base64.decode(sealed['ct'] as String)),
    );
    final len = ByteData.sublistView(clear).getUint32(0);
    final call =
        jsonDecode(utf8.decode(clear.sublist(4, 4 + len)))
            as Map<String, dynamic>;
    inner.add(call);
    final iv = secureBytes(12);
    final reply = gcmCrypt(
      true,
      deriveEnvelopeKey(secret, _kid, 'res'),
      iv,
      'ft-engage-envelope-v1|res|$_kid|$epk|${call['n']}',
      Uint8List(256)
        ..buffer.asByteData().setUint32(
          0,
          utf8.encode('{"s":202,"b":{"accepted":1}}').length,
        )
        ..setRange(4, 4 + 28, utf8.encode('{"s":202,"b":{"accepted":1}}')),
    );
    return TransportResponse(
      200,
      jsonEncode({'v': 1, 'iv': base64.encode(iv), 'ct': base64.encode(reply)}),
    );
  }
}

void main() {
  test(
    'calls to the API go sealed through one endpoint and the real answer comes back',
    () async {
      final server = FakeServer();
      final t = SealedTransport(
        server,
        endpoint: Uri.parse('https://api.example'),
      );
      final res = await t.post(Uri.parse('https://api.example/v1/events?x=1'), {
        'authorization': 'Bearer pk_test_abc',
        'content-type': 'application/json',
      }, jsonEncode({'events': []}));
      expect(res.status, 202);
      expect(jsonDecode(res.body), {'accepted': 1});
      expect(server.log, ['GET /v1/envelope/key', 'POST /v1/x']);
      final call = server.inner.single;
      expect(call['p'], '/v1/events?x=1');
      expect(call['h'], {'authorization': 'Bearer pk_test_abc'});
      expect(call['b'], {'events': []});
      await t.get(Uri.parse('https://api.example/v1/inbox'), {});
      expect(server.log.where((l) => l == 'GET /v1/envelope/key').length, 1);
    },
  );

  test(
    'without a server key it carries on in plain, and a key that cannot be fetched fails the call',
    () async {
      final off = FakeServer(keyStatus: 404);
      final plain = SealedTransport(
        off,
        endpoint: Uri.parse('https://api.example'),
      );
      expect(
        (await plain.post(
          Uri.parse('https://api.example/v1/events'),
          {},
          '{}',
        )).status,
        202,
      );
      expect(off.inner.single['plain'], true);
      final down = FakeServer(keyStatus: 503);
      final broken = SealedTransport(
        down,
        endpoint: Uri.parse('https://api.example'),
      );
      await expectLater(
        broken.post(Uri.parse('https://api.example/v1/events'), {}, '{}'),
        throwsA(isA<TransportException>()),
      );
      expect(down.inner, isEmpty);
    },
  );

  test(
    'a refused envelope fetches the key again and tries once more; other hosts are untouched',
    () async {
      final server = FakeServer(staleOnce: true);
      final t = SealedTransport(
        server,
        endpoint: Uri.parse('https://api.example'),
      );
      expect(
        (await t.get(Uri.parse('https://api.example/v1/me'), {})).status,
        202,
      );
      expect(server.log, [
        'GET /v1/envelope/key',
        'POST /v1/x',
        'GET /v1/envelope/key',
        'POST /v1/x',
      ]);
      await t.post(Uri.parse('https://elsewhere.example/thing'), {}, '{}');
      expect(server.inner.last['plain'], true);
    },
  );
}
