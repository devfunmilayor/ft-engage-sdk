import 'dart:convert';
import 'dart:typed_data';

import 'transport.dart';

/// How strict sealed calls are. Both settings are off by default.
class SealPolicy {
  const SealPolicy({
    this.requireSealed = false,
    this.pinnedServerKeys = const [],
  });

  /// Never send plain: a server without a key fails the call.
  final bool requireSealed;

  /// The server public keys (base64, as `GET /v1/envelope/key` gives them) the
  /// app accepts. Setting any also requires sealing.
  final List<String> pinnedServerKeys;

  bool get required => requireSealed || pinnedServerKeys.isNotEmpty;

  void checkKey(Uint8List publicKey) {
    if (pinnedServerKeys.isEmpty) return;
    final served = base64.encode(publicKey);
    if (!pinnedServerKeys.any(
      (pin) => base64.encode(base64.decode(pin)) == served,
    )) {
      throw const TransportException('envelope_key_not_pinned');
    }
  }
}
