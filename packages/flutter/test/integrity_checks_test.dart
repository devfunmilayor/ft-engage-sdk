import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_flutter/ft_engage_flutter.dart';

void main() {
  test(
    'a test run on a normal machine shows only that it is a debug build',
    () {
      expect(deviceIntegrityChecks(), anyOf(isEmpty, ['dev_build']));
    },
  );
}
