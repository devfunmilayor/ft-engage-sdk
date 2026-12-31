import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  test('conformance: screen text is the same on every platform', () {
    final fixture =
        jsonDecode(
              File(
                '../contracts/fixtures/conformance/screen_text.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;
    for (final c in fixture['cases'] as List<dynamic>) {
      final m = c as Map<String, dynamic>;
      expect(
        screenText(m['in'] as String),
        m['out'],
        reason: m['in'] as String,
      );
    }
  });

  test('a lone name and an address never leave a transfer screen', () {
    final events = <Map<String, Object?>>[];
    final recorder = InsightsRecorder(
      config: const InsightsConfig(),
      clock: FakeClock(epoch),
      random: Random(1),
      track: (name, {props = const {}, screen, at}) async => events.add(props),
    );
    recorder.screenViewed('/delivery');
    recorder.content(
      ScreenDigest(
        title: 'Chinedu',
        texts: ['12 Adeola Odeku Street, Victoria Island', 'Deliver today'],
        buttons: ['Pay Ifeanyi', 'Continue'],
        fields: const [
          ScreenField(
            label: 'Note for Folasade',
            filled: true,
            error: 'Emeka cannot receive this',
          ),
        ],
        errors: const [
          ScreenError(
            where: 'field',
            message: 'Emeka cannot receive this',
            field: 'Note for Folasade',
          ),
        ],
        dialog: 'Send to Aisha?',
      ),
    );
    recorder.tap(
      const TapSample(
        x: 1,
        y: 1,
        viewportWidth: 100,
        viewportHeight: 100,
        label: 'Chinedu',
      ),
    );
    final all = '$events ${recorder.trail.describe()}';
    for (final secret in [
      'Chinedu',
      'Adeola',
      'Odeku',
      'Victoria',
      'Ifeanyi',
      'Folasade',
      'Emeka',
      'Aisha',
    ]) {
      expect(all, isNot(contains(secret)));
    }
    expect(all, contains('Deliver today'));
    expect(all, contains('Continue'));
  });
}
