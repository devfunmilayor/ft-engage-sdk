import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  test('the package carries the shared name model', () {
    final shared = TextModel(
      jsonDecode(
            File(
              '../contracts/fixtures/edge_ai/person-name.json',
            ).readAsStringSync(),
          )
          as Map<String, Object?>,
    );
    for (final text in ['Chiamaka Okonkwo', 'Hi Tunde', 'Transfer Balance']) {
      expect(hideNames(text), maskNames(shared, text));
    }
  });

  test('with Edge AI off, names are masked on screen and in tap labels', () {
    final events = <Map<String, Object?>>[];
    final recorder = InsightsRecorder(
      config: const InsightsConfig(),
      clock: FakeClock(epoch),
      random: Random(1),
      track: (name, {props = const {}, screen, at}) async => events.add(props),
    );
    recorder.screenViewed('/transfer');
    recorder.content(
      ScreenDigest(
        title: 'Welcome back Chiamaka Okonkwo',
        texts: ['Balance today', 'Paid to Adeyemi Balogun', 'Hi Chiamaka'],
        buttons: ['Send to Chiamaka Okonkwo', 'Send Money'],
        fields: const [
          ScreenField(label: 'Note for Adeyemi Balogun', filled: false),
        ],
        errors: const [
          ScreenError(
            where: 'field',
            message: 'Chiamaka Okonkwo cannot receive this',
            field: 'Adeyemi Balogun',
          ),
        ],
        dialog: 'Pay Adeyemi Okonkwo',
      ),
    );
    recorder.tap(
      const TapSample(
        x: 1,
        y: 1,
        viewportWidth: 100,
        viewportHeight: 100,
        label: 'Chiamaka Okonkwo',
      ),
    );
    final all = '$events ${recorder.trail.describe()}';
    for (final name in ['Chiamaka', 'Okonkwo', 'Adeyemi', 'Balogun']) {
      expect(all, isNot(contains(name)));
    }
    expect(all, contains('Send to •••••••• ••••••• | Send Money'));
  });

  test('names in an error message do not leave with the crash report', () {
    final report = ErrorReport.from(
      StateError('No wallet for Chiamaka Okonkwo'),
      null,
    );
    expect(report.props['message'], isNot(contains('Okonkwo')));
  });
}
