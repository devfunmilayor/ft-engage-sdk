import 'dart:async';
import 'dart:convert';

import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

import 'support.dart';

Map<String, Object?> message(
  String id, {
  bool essential = false,
  bool direct = false,
  String event = 'app.opened',
}) => {
  'id': id,
  'trigger': {'event': event},
  'layout': 'modal',
  'title': id,
  'body': 'body',
  'delaySeconds': 0,
  'maxShows': 5,
  'minHoursBetween': 0,
  'essential': essential,
  'direct': direct,
};

void main() {
  late FakeClock clock;
  late MemoryStore store;
  late String? body;

  String feed(Map<String, Object?> calm, [List<Object?>? messages]) =>
      jsonEncode({
        'messages': messages ?? [message('a'), message('b')],
        'calm': calm,
      });

  InAppEngine make() => InAppEngine(
    store: store,
    clock: clock,
    track: (name, {props = const {}}) async {},
    fetch: () async => body,
  );

  setUp(() {
    clock = FakeClock(DateTime.utc(2026, 11, 27, 9));
    store = MemoryStore();
  });

  Future<InAppMessage?> open(
    InAppEngine engine, [
    String event = 'app.opened',
    String? screen,
  ]) async {
    InAppMessage? got;
    final sub = engine.due.listen((m) => got = m);
    engine.onEvent(event, screen);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await sub.cancel();
    return got;
  }

  Future<void> see(InAppEngine engine, InAppMessage m) async {
    await engine.shown(m);
    await engine.dismissed(m);
  }

  test('the daily limit holds across messages, restarts and offline', () async {
    body = feed({'popupDailyCap': 2});
    final engine = make();
    await engine.load();
    await engine.refresh();
    await see(engine, (await open(engine))!);
    await see(engine, (await open(engine))!);
    expect(await open(engine), isNull);

    body = null;
    final later = make();
    await later.load();
    expect(await open(later), isNull);
    clock.advance(const Duration(hours: 25));
    expect(await open(later), isNotNull);
  });

  test('what is not a promotion passes the limit and is not counted', () async {
    body = feed(
      {'popupDailyCap': 1},
      [message('note', essential: true)],
    );
    final engine = make();
    await engine.load();
    await engine.refresh();
    await see(engine, (await open(engine))!);
    await see(engine, (await open(engine))!);
  });

  test('nothing shows on a marked screen, and what is up comes down', () async {
    body = feed(
      {
        'sensitiveScreens': ['otp'],
      },
      [
        message('a'),
        message('reply', essential: true, direct: true),
      ],
    );
    final engine = make();
    await engine.load();
    engine.screenChanged('otp');
    final offered = <String>[];
    final gone = <String>[];
    engine.due.listen((m) => offered.add(m.id));
    engine.withdrawn.listen((m) => gone.add(m.id));
    await engine.refresh();
    engine.onEvent('app.opened', 'otp');
    engine.offerHelp('x', (title: 't', body: 'b'));
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(offered, isEmpty);

    engine.onEvent('app.opened', 'home');
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(offered, hasLength(1));
    engine.screenChanged('otp');
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(gone, offered);
    expect(await open(engine), isNull);
  });

  test('an app marks its own screens', () async {
    body = feed({});
    final engine = make();
    await engine.load();
    await engine.refresh();
    engine.sensitiveScreens = {'pin'};
    expect(await open(engine, 'app.opened', 'pin'), isNull);
    expect(await open(engine, 'app.opened', 'home'), isNotNull);
  });

  test('a failed payment holds promotions offline until one works', () async {
    body = feed(
      {'paymentHoldHours': 24},
      [message('offer'), message('rescue', essential: true)],
    );
    final engine = make();
    await engine.load();
    await engine.refresh();
    body = null;
    engine.onEvent('payment.failed', null);
    final first = await open(engine);
    expect(first!.id, 'rescue');
    await see(engine, first);

    final later = make();
    await later.load();
    expect((await open(later))!.id, 'rescue');

    final third = make();
    await third.load();
    third.onEvent('payment.succeeded', null);
    final got = <String>{};
    for (var i = 0; i < 2; i++) {
      final m = (await open(third))!;
      got.add(m.id);
      await see(third, m);
      clock.advance(const Duration(minutes: 1));
    }
    expect(got, contains('offer'));
  });
}
