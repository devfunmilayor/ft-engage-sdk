import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart' as pc;

const _label = 'ft-engage-envelope-v1';

class EnvelopeKey {
  const EnvelopeKey(this.kid, this.publicKey);

  final String kid;
  final Uint8List publicKey;
}

class SealedCall {
  const SealedCall(this.envelope, this.open);

  final Map<String, Object?> envelope;
  final Map<String, dynamic> Function(Map<String, dynamic> reply) open;
}

int bucketFor(int length) {
  var size = 256;
  while (size < length) {
    size *= 2;
  }
  return size;
}

Uint8List _pad(List<int> data) {
  final out = Uint8List(bucketFor(data.length + 4));
  ByteData.view(out.buffer).setUint32(0, data.length);
  out.setRange(4, 4 + data.length, data);
  return out;
}

Uint8List _unpad(Uint8List data) {
  final length = ByteData.view(data.buffer, data.offsetInBytes).getUint32(0);
  return Uint8List.sublistView(data, 4, 4 + length);
}

final _params = pc.ECDomainParameters('prime256v1');

BigInt _int(List<int> bytes) =>
    bytes.fold(BigInt.zero, (a, b) => (a << 8) | BigInt.from(b));

Uint8List _bytes(BigInt value, int length) => Uint8List.fromList([
  for (var i = length - 1; i >= 0; i--)
    ((value >> (8 * i)) & BigInt.from(255)).toInt(),
]);

Uint8List secureBytes(int length, [Random? random]) {
  final r = random ?? Random.secure();
  return Uint8List.fromList([for (var i = 0; i < length; i++) r.nextInt(256)]);
}

Uint8List deriveEnvelopeKey(Uint8List secret, String kid, String direction) {
  final out = Uint8List(32);
  final hkdf = pc.HKDFKeyDerivator(pc.SHA256Digest())
    ..init(
      pc.HkdfParameters(
        secret,
        32,
        Uint8List.fromList(utf8.encode(_label)),
        Uint8List.fromList(utf8.encode('$kid|$direction')),
      ),
    );
  hkdf.deriveKey(null, 0, out, 0);
  return out;
}

Uint8List gcmCrypt(
  bool encrypt,
  Uint8List key,
  List<int> iv,
  String aad,
  Uint8List input,
) {
  final cipher = pc.GCMBlockCipher(pc.AESEngine())
    ..init(
      encrypt,
      pc.AEADParameters(
        pc.KeyParameter(key),
        128,
        Uint8List.fromList(iv),
        Uint8List.fromList(utf8.encode(aad)),
      ),
    );
  return cipher.process(input);
}

SealedCall sealCall(
  EnvelopeKey key, {
  required String method,
  required String path,
  Map<String, String> headers = const {},
  Object? body,
  required int nowMs,
  Uint8List? privateKey,
  List<int>? iv,
  String? nonce,
  Random? random,
}) {
  final d = privateKey != null
      ? _int(privateKey)
      : _int(secureBytes(48, random)) % (_params.n - BigInt.one) + BigInt.one;
  final mine = _params.G * d;
  final epkBytes = mine!.getEncoded(false);
  final epk = base64.encode(epkBytes);
  final theirs = _params.curve.decodePoint(key.publicKey)!;
  final agreement = pc.ECDHBasicAgreement()..init(pc.ECPrivateKey(d, _params));
  final secret = _bytes(
    agreement.calculateAgreement(pc.ECPublicKey(theirs, _params)),
    32,
  );
  final n = nonce ?? base64.encode(secureBytes(12, random));
  final plain = utf8.encode(
    jsonEncode({
      'm': method,
      'p': path,
      if (headers.isNotEmpty) 'h': headers,
      'b': ?body,
      't': nowMs,
      'n': n,
    }),
  );
  final nonceBytes = iv ?? secureBytes(12, random);
  final sealed = gcmCrypt(
    true,
    deriveEnvelopeKey(secret, key.kid, 'req'),
    nonceBytes,
    '$_label|req|${key.kid}|$epk',
    _pad(plain),
  );
  final envelope = {
    'v': 1,
    'kid': key.kid,
    'epk': epk,
    'iv': base64.encode(nonceBytes),
    'ct': base64.encode(sealed),
  };
  Map<String, dynamic> open(Map<String, dynamic> reply) {
    final clear = gcmCrypt(
      false,
      deriveEnvelopeKey(secret, key.kid, 'res'),
      base64.decode(reply['iv'] as String),
      '$_label|res|${key.kid}|$epk|$n',
      Uint8List.fromList(base64.decode(reply['ct'] as String)),
    );
    return jsonDecode(utf8.decode(_unpad(clear))) as Map<String, dynamic>;
  }

  return SealedCall(envelope, open);
}

class EnvelopeStream {
  EnvelopeStream._(this.hello, this._up, this._down, this._kid, this._epk);

  factory EnvelopeStream.start(
    EnvelopeKey key, {
    Uint8List? privateKey,
    Random? random,
  }) {
    final d = privateKey != null
        ? _int(privateKey)
        : _int(secureBytes(48, random)) % (_params.n - BigInt.one) + BigInt.one;
    final epk = base64.encode((_params.G * d)!.getEncoded(false));
    final agreement = pc.ECDHBasicAgreement()
      ..init(pc.ECPrivateKey(d, _params));
    final secret = _bytes(
      agreement.calculateAgreement(
        pc.ECPublicKey(_params.curve.decodePoint(key.publicKey)!, _params),
      ),
      32,
    );
    return EnvelopeStream._(
      {'t': 'hello', 'v': 1, 'kid': key.kid, 'epk': epk},
      deriveEnvelopeKey(secret, key.kid, 'ws-up'),
      deriveEnvelopeKey(secret, key.kid, 'ws-down'),
      key.kid,
      epk,
    );
  }

  final Map<String, Object?> hello;
  final Uint8List _up;
  final Uint8List _down;
  final String _kid;
  final String _epk;
  int _sent = 0;
  int _received = 0;

  List<int> _iv(int n) {
    final iv = Uint8List(12);
    final view = ByteData.view(iv.buffer);
    view.setUint32(4, n ~/ 0x100000000);
    view.setUint32(8, n % 0x100000000);
    return iv.toList();
  }

  String seal(String message) {
    final n = _sent++;
    return base64.encode(
      gcmCrypt(
        true,
        _up,
        _iv(n),
        '$_label|ws-up|$_kid|$_epk|$n',
        _pad(utf8.encode(message)),
      ),
    );
  }

  String open(String frame) {
    final n = _received++;
    final clear = gcmCrypt(
      false,
      _down,
      _iv(n),
      '$_label|ws-down|$_kid|$_epk|$n',
      Uint8List.fromList(base64.decode(frame)),
    );
    return utf8.decode(_unpad(clear));
  }
}
