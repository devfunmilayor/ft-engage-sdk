import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_flutter/src/install_source.dart';

const _channel = MethodChannel('ft_engage/install_source');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  test('reads the install and update dates the phone gives', () async {
    messenger.setMockMethodCallHandler(
      _channel,
      (call) async => {'installed': 1000, 'updated': 2000},
    );
    final dates = await readInstallDates();
    expect(
      dates.installed,
      DateTime.fromMillisecondsSinceEpoch(1000, isUtc: true),
    );
    expect(
      dates.updated,
      DateTime.fromMillisecondsSinceEpoch(2000, isUtc: true),
    );
  });

  test('gives no dates when the native side is missing', () async {
    final dates = await readInstallDates();
    expect(dates.installed, isNull);
    expect(dates.updated, isNull);
  });
}
