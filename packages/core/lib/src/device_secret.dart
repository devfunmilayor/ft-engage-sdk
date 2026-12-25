import 'dart:convert';
import 'dart:math';

import 'storage.dart';

const deviceSecretKey = 'ft_engage.device_secret';
const deviceSecretHeader = 'x-engage-device-secret';

Future<String> keptDeviceSecret(KeyValueStore store) async {
  final kept = await store.read(deviceSecretKey);
  if (kept != null) return kept;
  final random = Random.secure();
  final made = base64Url
      .encode([for (var i = 0; i < 32; i++) random.nextInt(256)])
      .replaceAll('=', '');
  await store.write(deviceSecretKey, made);
  return await store.read(deviceSecretKey) ?? made;
}
