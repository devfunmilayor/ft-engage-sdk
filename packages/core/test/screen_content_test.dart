import 'dart:math';

import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

import 'support.dart';

class _Rig {
  _Rig() : clock = FakeClock(epoch) {
    recorder = InsightsRecorder(
      config: const InsightsConfig(),
      clock: clock,
      random: Random(1),
      track: (name, {props = const {}, screen, at}) async {
        events.add((name, props, screen));
      },
    );
  }

  final FakeClock clock;
  final List<(String, Map<String, Object?>, String?)> events = [];
  late final InsightsRecorder recorder;

  List<Map<String, Object?>> named(String name) => [
    for (final e in events)
      if (e.$1 == name) e.$2,
  ];
}

ScreenDigest _topUp({String? error, bool filled = false}) => ScreenDigest(
  title: 'Top up',
  texts: ['Wallet balance ₦12,500.00', 'Choose an amount', 'Choose an amount'],
  buttons: ['Continue', 'Cancel'],
  fields: [ScreenField(label: 'Amount', filled: filled, error: error)],
  errors: [
    if (error != null)
      ScreenError(where: 'field', field: 'Amount', message: error),
  ],
);

void main() {
  test('screen text keeps words and masks emails, money and long numbers', () {
    expect(redactText('Send money'), 'Send money');
    expect(
      redactText('Balance ₦125,400.50 available'),
      'Balance ₦••• available',
    );
    expect(redactText('Sent to ada@example.com'), 'Sent to •••@•••');
    expect(redactText('Account 0123456789'), 'Account ••••••••••');
    expect(redactText('Step 2 of 3'), 'Step 2 of 3');
    expect(redactText('  '), isNull);
    expect(redactText('x' * 300)!.length, 120);
  });

  test('a digest becomes compact, masked properties and ignores repeats', () {
    final props = _topUp(error: 'Enter at least ₦100').toProps();
    expect(props['title'], 'Top up');
    expect(props['texts'], 'Wallet balance ₦••• | Choose an amount');
    expect(props['buttons'], 'Continue | Cancel');
    expect(props['fields'], 'Amount (empty, error)');
    expect(props['errors'], 'Enter at least ₦•••');
    expect(props['button_count'], 2);
    final long = ScreenDigest(
      texts: [for (var i = 0; i < 40; i++) 'Line number $i of the screen'],
    );
    expect((long.toProps()['texts']! as String).length, lessThanOrEqualTo(256));
    expect(long.texts.length, 24);
  });

  test('content is sent once per real change and each new error once', () {
    final rig = _Rig();
    rig.recorder.content(_topUp());
    expect(rig.events, isEmpty);
    rig.recorder.screenViewed('/topUpAmount');
    rig.recorder.content(_topUp());
    rig.recorder.content(_topUp());
    expect(rig.named('screen.changed').length, 1);
    rig.recorder.content(_topUp(error: 'Enter an amount'));
    rig.recorder.content(_topUp(error: 'Enter an amount', filled: true));
    expect(rig.named('screen.changed').length, 3);
    expect(rig.named('ui.error_shown'), [
      {
        'sid': rig.named('screen.changed').first['sid'],
        'where': 'field',
        'message': 'Enter an amount',
        'field': 'Amount',
      },
    ]);
  });

  test(
    'errors carry their app frames, a stable signature and the trail, deduplicated',
    () {
      final rig = _Rig();
      rig.recorder.screenViewed('/topUpAmount');
      rig.recorder.tap(
        const TapSample(
          x: 10,
          y: 10,
          viewportWidth: 400,
          viewportHeight: 800,
          dead: false,
          label: 'Continue',
        ),
      );
      final stack = StackTrace.fromString(
        '#0      List.first (dart:core-patch/growable_array.dart:343:5)\n'
        '#1      TopUpCubit.submit (package:examplewallet/top_up/top_up_cubit.dart:42:18)\n'
        '#2      _InkResponseState.handleTap (package:flutter/src/material/ink_well.dart:1170:21)\n',
      );
      rig.recorder.error(StateError('No element for 4111111111111111'), stack);
      rig.recorder.error(StateError('No element for 4111111111111111'), stack);
      final sent = rig.named('app.error');
      expect(sent.length, 1);
      expect(sent.single['type'], 'StateError');
      expect(
        sent.single['message'],
        'Bad state: No element for ••••••••••••••••',
      );
      expect(sent.single['frames'], 'TopUpCubit.submit (top_up_cubit.dart:42)');
      expect(sent.single['trail'], '/topUpAmount > tap Continue');
      expect(
        sent.single['signature'],
        ErrorReport.from(StateError('other text'), stack).signature,
      );
      rig.clock.advance(const Duration(minutes: 2));
      rig.recorder.error(StateError('again'), stack, fatal: true);
      expect(rig.named('app.error').last['fatal'], true);
    },
  );

  test('the trail keeps the latest steps and fits in one property', () {
    final trail = Trail(size: 3);
    for (final s in ['a', 'b', 'b', 'c', 'd']) {
      trail.add(s);
    }
    expect(trail.steps, ['b', 'c', 'd']);
    expect(trail.describe(), 'b > c > d');
  });
}
