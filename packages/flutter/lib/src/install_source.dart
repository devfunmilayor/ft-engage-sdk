import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

const _doneKey = 'install_source.done';
const _triesKey = 'install_source.tries';
const _maxTries = 3;
const _channel = MethodChannel('ft_engage/install_source');

typedef InstallSource = ({String? referrer, String? appleToken});

/// The app's package name on Android or bundle id on iOS, or null when the
/// native side is not available. Sent at registration so each install says
/// which app it belongs to.
Future<String?> readAppId() async {
  try {
    return await _channel.invokeMethod<String>('appId');
  } on Object {
    return null;
  }
}

/// The phone's model, such as `iPhone 15` or `Google Pixel 8`, or null when
/// the native side is not available. Sent at registration so the console can
/// show which device a person uses.
Future<String?> readDeviceModel() async {
  try {
    final raw = await _channel.invokeMethod<String>('deviceModel');
    final text = raw?.trim();
    return text == null || text.isEmpty
        ? null
        : (text.length > 64 ? text.substring(0, 64) : text);
  } on Object {
    return null;
  }
}

/// The phone's own zone name, such as `Africa/Lagos`, or null when the native
/// side is not available. Dart alone only sees an abbreviation such as `WAT`.
Future<String?> readDeviceTimezone() async {
  try {
    final raw = await _channel.invokeMethod<String>('timezone');
    final text = raw?.trim();
    return text == null || text.isEmpty ? null : text;
  } on Object {
    return null;
  }
}

typedef InstallDates = ({DateTime? installed, DateTime? updated});

/// When the app was first installed and last updated, from the phone. Empty
/// when the native side is not available.
Future<InstallDates> readInstallDates() async {
  try {
    final found = await _channel.invokeMapMethod<String, int>('installDates');
    DateTime? at(int? ms) => ms == null || ms <= 0
        ? null
        : DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
    return (installed: at(found?['installed']), updated: at(found?['updated']));
  } on Object {
    return (installed: null, updated: null);
  }
}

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

/// `17.2` from iOS's "Version 17.2 (Build 21C62)", or null when there is no
/// number in [raw].
String? parseOsVersion(String? raw) {
  final found = RegExp(r'(\d+)(?:\.(\d+))?').firstMatch(raw ?? '');
  if (found == null) return null;
  final minor = found.group(2);
  return minor == null ? found.group(1) : '${found.group(1)}.$minor';
}

String? _platformOsVersion() {
  try {
    return parseOsVersion(Platform.operatingSystemVersion);
  } on Object {
    return null;
  }
}

/// Sends the install source once, so installs from FT.Engage links and
/// Search Ads count toward the right campaign without app code. A failed or
/// early attempt is tried again on the next two launches.
///
/// With [probable] (an iPhone first open that has no Search Ads token), the
/// install is matched to a recent link click by network and OS version
/// ([osVersion], default the device's), asked once, on the first launch only.
Future<void> reportInstallSource(
  EngageClient client,
  KeyValueStore store, {
  Future<InstallSource> Function() read = readInstallSource,
  bool probable = false,
  String? Function() osVersion = _platformOsVersion,
}) async {
  if (!client.canCollect || await store.read(_doneKey) != null) return;
  final tries = int.tryParse(await store.read(_triesKey) ?? '') ?? 0;
  if (tries >= _maxTries) return;
  final found = await read();
  final nothing =
      (found.referrer ?? '').isEmpty && (found.appleToken ?? '').isEmpty;
  if (nothing && !(probable && tries == 0)) {
    await store.write(_doneKey, '1');
    return;
  }
  await store.write(_triesKey, '${tries + 1}');
  final result = await client.reportAttribution(
    referrer: found.referrer,
    appleToken: found.appleToken,
    probable: nothing,
    osVersion: nothing ? osVersion() : null,
  );
  if (nothing) {
    await store.write(_doneKey, '1');
    return;
  }
  if (result != null && !result.retry) await store.write(_doneKey, '1');
}

Future<void> forgetInstallSource(KeyValueStore store) async {
  await store.delete(_doneKey);
  await store.delete(_triesKey);
}
