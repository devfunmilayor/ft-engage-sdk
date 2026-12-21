import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_flutter/src/install_source.dart';

const _channel = MethodChannel('ft_engage/install_source');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  test('reads the zone name the phone gives', () async {
    messenger.setMockMethodCallHandler(
      _channel,
      (call) async => call.method == 'timezone' ? ' Africa/Lagos ' : null,
    );
    expect(await readDeviceTimezone(), 'Africa/Lagos');
  });

  test('gives nothing when the native side is missing or empty', () async {
    expect(await readDeviceTimezone(), isNull);
    messenger.setMockMethodCallHandler(_channel, (call) async => '');
    expect(await readDeviceTimezone(), isNull);
  });
}
