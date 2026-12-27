import 'dart:convert';

import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

import 'support.dart';

Map<String, Object?> message(
  String id, {
  String event = 'app.opened',
  bool direct = false,
}) => {
  'id': id,
  'trigger': {'event': event},
  'layout': 'modal',
  'title': 'Hi',
  'body': 'Welcome back.',
  'delaySeconds': 0,
  'maxShows': 1,
  'minHoursBetween': 24,
  'updatedAt': '2026-12-27T10:00:00.000Z',
  if (direct) 'direct': true,
};

/// An app starts the SDK before it draws anything, so messages can come due
/// before `EngageInApp` is there to draw them.
void main() {
  late FakeClock clock;
  late MemoryStore store;
  late String? body;
  late InAppEngine engine;

  InAppEngine make() => InAppEngine(
    store: store,
    clock: clock,
    track: (name, {props = const {}}) async {},
    fetch: () async => body,
  );

  String feed(List<Map<String, Object?>> messages) =>
      jsonEncode({'messages': messages});

  Future<void> settle() async {
    for (var i = 0; i < 4; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  setUp(() {
    clock = FakeClock(DateTime.utc(2026, 12, 27, 14, 30));
    store = MemoryStore();
    body = feed([message('m1')]);
    engine = make();
  });

  test('a message due before the app draws is kept until it does', () async {
    await engine.refresh();
    engine.onEvent('app.opened', null);
    await settle();
    final seen = <InAppMessage>[];
    engine.due.listen(seen.add);
    await settle();
    expect(seen.map((m) => m.id), ['m1']);
  });

  test('a message nobody drew does not block the next one', () async {
    body = feed([message('m1'), message('m2', event: 'screen.viewed')]);
    await engine.refresh();
    engine.onEvent('app.opened', null);
    await settle();
    final seen = <InAppMessage>[];
    engine.due.listen(seen.add);
    await settle();
    for (final m in seen.toList()) {
      await engine.shown(m);
      await engine.dismissed(m);
    }
    engine.onEvent('screen.viewed', 'home');
    await settle();
    expect(seen.map((m) => m.id), contains('m2'));
  });

  test(
    'a campaign message that arrives before the app draws is kept',
    () async {
      body = feed([message('d1', event: 'screen.viewed', direct: true)]);
      await engine.refresh();
      await settle();
      final seen = <InAppMessage>[];
      engine.due.listen(seen.add);
      await settle();
      expect(seen.map((m) => m.id), ['d1']);
    },
  );

  test(
    'a message fetched just after the app opened shows in that run',
    () async {
      engine.onEvent('app.opened', null);
      final seen = <InAppMessage>[];
      engine.due.listen(seen.add);
      await engine.refresh();
      await settle();
      expect(seen.map((m) => m.id), ['m1']);
      await engine.shown(seen.single);
      await engine.dismissed(seen.single);
      await engine.refresh(force: true);
      await settle();
      expect(seen, hasLength(1));
    },
  );

  test('a kept message that was paused meanwhile is dropped', () async {
    await engine.refresh();
    engine.onEvent('app.opened', null);
    await settle();
    body = feed([]);
    await engine.refresh(force: true);
    final seen = <InAppMessage>[];
    engine.due.listen(seen.add);
    await settle();
    expect(seen, isEmpty);
  });

  test('an event from a while ago is not answered', () async {
    final seen = <InAppMessage>[];
    engine.due.listen(seen.add);
    engine.onEvent('app.opened', null);
    clock.advance(const Duration(seconds: 31));
    await engine.refresh();
    await settle();
    expect(seen, isEmpty);
  });

  test('a failed fetch is tried again at the next chance', () async {
    final good = body;
    body = null;
    await engine.refresh();
    body = good;
    await engine.refresh();
    expect(engine.messages.map((m) => m.id), ['m1']);
  });

  test('releasing a message lets the next one show', () async {
    body = feed([message('m1'), message('m2', event: 'screen.viewed')]);
    final seen = <InAppMessage>[];
    engine.due.listen(seen.add);
    await engine.refresh();
    engine.onEvent('app.opened', null);
    await settle();
    engine.release(seen.single);
    engine.onEvent('screen.viewed', 'home');
    await settle();
    expect(seen.map((m) => m.id), ['m1', 'm2']);
  });
}
