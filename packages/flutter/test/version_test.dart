import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

String _find(String path, String pattern) {
  final match = RegExp(
    pattern,
    multiLine: true,
  ).firstMatch(File(path).readAsStringSync());
  expect(match, isNotNull, reason: 'no version found in $path');
  return match!.group(1)!;
}

void main() {
  test('the version sent with every device is the one in the pubspecs', () {
    expect(sdkVersion, _find('pubspec.yaml', r'^version:\s*(\S+)'));
    expect(sdkVersion, _find('../core/pubspec.yaml', r'^version:\s*(\S+)'));
  });

  test(
    'the iOS and Android plugin builds read the version from the pubspec',
    () {
      for (final path in [
        'ios/ft_engage_flutter.podspec',
        'android/build.gradle',
      ]) {
        final line = _find(path, r'^\s*(?:s\.)?version\s*=(.*)$');
        expect(line, contains('pubspec.yaml'), reason: path);
      }
    },
  );

  test('the native iOS and Android SDKs report the same version', () {
    final ios = _find(
      '../ios/Sources/FtEngage/FtEngage.swift',
      r'ftEngageSdkVersion = "([^"]+)"',
    );
    expect(
      _find(
        '../android/ftengage/src/main/kotlin/io/ftengage/FtEngage.kt',
        r'SDK_VERSION = "([^"]+)"',
      ),
      ios,
    );
    for (final module in ['ftengage', 'ftengage-chat', 'ftengage-calls']) {
      expect(
        _find(
          '../android/$module/build.gradle.kts',
          r'"ftEngageVersion"\) as String\?\) \?: "([^"]+)"',
        ),
        ios,
        reason: module,
      );
    }
  });
}
