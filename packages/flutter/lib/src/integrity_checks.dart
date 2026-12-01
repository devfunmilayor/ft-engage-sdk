import 'dart:io';

import 'package:flutter/foundation.dart';

const _suPaths = [
  '/system/bin/su',
  '/system/xbin/su',
  '/sbin/su',
  '/system/su',
  '/su/bin/su',
  '/data/local/su',
  '/data/local/xbin/su',
  '/data/adb/magisk',
  '/sbin/.magisk',
  '/system/app/Superuser.apk',
];
const _emulatorFiles = [
  '/dev/qemu_pipe',
  '/dev/socket/qemud',
  '/system/lib/libc_malloc_debug_qemu.so',
  '/sys/qemu_trace',
  '/system/bin/qemu-props',
];
const _jailbreakPaths = [
  '/Applications/Cydia.app',
  '/Applications/Sileo.app',
  '/Applications/Zebra.app',
  '/Library/MobileSubstrate/MobileSubstrate.dylib',
  '/bin/bash',
  '/usr/sbin/sshd',
  '/etc/apt',
  '/var/jb',
  '/usr/lib/libjailbreak.dylib',
];
final _hookLibs = RegExp(
  r'frida|gum-js-loop|gadget|xposed|lsposed|substrate|libriru',
  caseSensitive: false,
);

bool _exists(String path) {
  try {
    return File(path).existsSync() || Directory(path).existsSync();
  } on Object {
    return false;
  }
}

/// What this device and app show, read from Dart: rooted or jailbroken,
/// emulator or simulator, hooking libraries loaded, and a debug build. For
/// Play Integrity or App Attest, pass a token provider from a plugin.
List<String> deviceIntegrityChecks() {
  if (kIsWeb) return const [];
  final out = <String>[];
  if (Platform.isAndroid) {
    if (_suPaths.any(_exists)) out.add('root');
    if (_emulatorFiles.any(_exists)) out.add('emulator');
    try {
      if (_hookLibs.hasMatch(File('/proc/self/maps').readAsStringSync())) {
        out.add('hooked');
      }
    } on Object {
      return out;
    }
  } else if (Platform.isIOS) {
    if (Platform.environment.containsKey('SIMULATOR_DEVICE_NAME')) {
      out.add('simulator');
    } else if (_jailbreakPaths.any(_exists)) {
      out.add('jailbreak');
    }
    final inserted = Platform.environment['DYLD_INSERT_LIBRARIES'];
    if (inserted != null && inserted.isNotEmpty) out.add('hooked');
  }
  if (!kReleaseMode) out.add('dev_build');
  return out;
}
