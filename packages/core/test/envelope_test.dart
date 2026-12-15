import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ft_engage_core/src/envelope.dart';
import 'package:test/test.dart';

void main() {
  final v =
      jsonDecode(File('test/fixtures/envelope_vector.json').readAsStringSync())
          as Map<String, dynamic>;
  final key = EnvelopeKey(
    v['kid'] as String,
    Uint8List.fromList(base64.decode(v['serverPublicKey'] as String)),
  );

  test(
    'the SDK seals a call to exactly the bytes the server code makes, and opens its reply',
    () {
      final call = v['call'] as Map<String, dynamic>;
      final sealed = sealCall(
        key,
        method: call['m'] as String,
        path: call['p'] as String,
        headers: Map<String, String>.from(call['h'] as Map),
        nowMs: call['t'] as int,
        privateKey: Uint8List.fromList(
          base64.decode(v['ephemeralPrivate'] as String),
        ),
        iv: base64.decode(v['iv'] as String),
        nonce: v['nonce'] as String,
      );
      expect(sealed.envelope, v['request']);
      expect(sealed.open(v['reply'] as Map<String, dynamic>), v['answer']);
    },
  );

  test(
    'a fresh call differs every time, is padded, and a tampered reply is refused',
    () {
      final a = sealCall(key, method: 'GET', path: '/v1/me', nowMs: 1);
      final b = sealCall(key, method: 'GET', path: '/v1/me', nowMs: 1);
      expect(a.envelope['epk'], isNot(b.envelope['epk']));
      expect(base64.decode(a.envelope['ct'] as String).length, 256 + 16);
      expect(
        () => a.open(Map<String, dynamic>.from(v['reply'] as Map)),
        throwsA(anything),
      );
      expect(bucketFor(5000), 8192);
    },
  );
}
