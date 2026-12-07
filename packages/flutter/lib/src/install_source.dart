import 'package:flutter/services.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

const _doneKey = 'install_source.done';
const _triesKey = 'install_source.tries';
const _maxTries = 3;
const _channel = MethodChannel('ft_engage/install_source');

typedef InstallSource = ({String? referrer, String? appleToken});

/// Reads where the app was installed from: the Google Play install referrer
/// on Android, the Apple Search Ads token on iOS 14.3 and later. Empty when
/// the platform has neither or the native side is not available.
Future<InstallSource> readInstallSource() async {
  try {
    final found = await _channel.invokeMapMethod<String, String>('read');
    return (referrer: found?['referrer'], appleToken: found?['appleToken']);
  } on Object {
    return (referrer: null, appleToken: null);
  }
}

/// Sends the install source once, so installs from FT.Engage links and
/// Search Ads count toward the right campaign without app code. A failed or
/// early attempt is tried again on the next two launches.
Future<void> reportInstallSource(
  EngageClient client,
  KeyValueStore store, {
  Future<InstallSource> Function() read = readInstallSource,
}) async {
  if (!client.canCollect || await store.read(_doneKey) != null) return;
  final tries = int.tryParse(await store.read(_triesKey) ?? '') ?? 0;
  if (tries >= _maxTries) return;
  final found = await read();
  if ((found.referrer ?? '').isEmpty && (found.appleToken ?? '').isEmpty) {
    await store.write(_doneKey, '1');
    return;
  }
  await store.write(_triesKey, '${tries + 1}');
  final result = await client.reportAttribution(
    referrer: found.referrer,
    appleToken: found.appleToken,
  );
  if (result != null && !result.retry) await store.write(_doneKey, '1');
}

Future<void> forgetInstallSource(KeyValueStore store) async {
  await store.delete(_doneKey);
  await store.delete(_triesKey);
}
