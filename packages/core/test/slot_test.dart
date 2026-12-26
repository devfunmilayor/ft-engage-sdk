import 'dart:convert';

import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

import 'support.dart';

class Server implements Transport {
  int status = 200;
  String reply = '{"ok":true}';
  final reports = <Map<String, dynamic>>[];

  @override
  Future<TransportResponse> post(
    Uri url,
    Map<String, String> headers,
    String body,
  ) async {
    if (url.path != '/v1/slots') return const TransportResponse(200, '{}');
    reports.add(jsonDecode(body) as Map<String, dynamic>);
    return TransportResponse(status, reply);
  }
}

class Now implements Clock {
  DateTime at = DateTime.utc(2027);

  @override
  DateTime now() => at;
}

Future<EngageClient> client(
  Server server,
  Now clock, {
  MemoryStore? store,
  bool requireConsent = false,
}) => EngageClient.create(
  config: EngageConfig(
    publicKey: testKey,
    endpoint: Uri.parse('https://api.example.com'),
    appVersion: '3.2.0',
    requireConsent: requireConsent,
  ),
  transport: server,
  storage: store ?? MemoryStore(),
  clock: clock,
);

Future<bool> seen(
  EngageClient c,
  String id, {
  String? screen = 'Home',
  num? width,
  num? height,
}) => c.slotSeen(
  id: id,
  platform: 'android',
  sdk: 'flutter',
  release: true,
  screen: screen,
  width: width,
  height: height,
);

Map<String, Object?> message(
  String id, {
  String? slot = 'home_top',
  String layout = 'banner',
  int priority = 50,
  bool holdout = false,
  bool direct = false,
  String updatedAt = '2027-01-01T00:00:00Z',
  bool design = true,
}) => {
  'id': id,
  'trigger': {'event': 'app.opened'},
  'layout': 'banner',
  'title': 't',
  'body': 'b',
  'priority': priority,
  'holdout': holdout,
  'direct': direct,
  'updatedAt': updatedAt,
  'slot': ?slot,
  if (design)
    'design': {
      'layout': layout,
      'pages': [
        {
          'blocks': [
            {'type': 'heading', 'text': id},
          ],
        },
      ],
    },
};

class Engine {
  Engine(this.messages, {MemoryStore? store}) : store = store ?? MemoryStore() {
    engine = InAppEngine(
      store: this.store,
      clock: Now(),
      track: (name, {props = const {}}) async =>
          events.add('$name ${props['message']}'),
      fetch: () async => jsonEncode({'messages': messages}),
      session: () async => session,
      consented: () => consent,
    );
  }

  List<Map<String, Object?>> messages;
  final MemoryStore store;
  late final InAppEngine engine;
  final events = <String>[];
  int session = 1;
  bool consent = true;
}

void main() {
  test('the highest priority message fills a slot, then the newest', () async {
    final e = Engine([
      message('low', priority: 10),
      message('old', priority: 90),
      message('new', priority: 90, updatedAt: '2027-02-01T00:00:00Z'),
      message('other', slot: 'cart', priority: 100),
      message('card', layout: 'modal', priority: 100),
      message('plain', design: false, priority: 100),
    ]);
    var changes = 0;
    e.engine.onChange(() => changes++);
    await e.engine.refresh();
    expect(changes, 1);
    expect(e.engine.slotMessage('home_top')!.id, 'new');
    expect(e.engine.slotMessage('nothing'), isNull);
  });

  test('a slot message never pops up', () async {
    final e = Engine([message('s', direct: true)]);
    final due = <InAppMessage>[];
    e.engine.due.listen(due.add);
    await e.engine.refresh();
    e.engine.onEvent('app.opened', null);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(due, isEmpty);
  });

  test('closed stays closed, across restarts, until forgotten', () async {
    final e = Engine([message('a', priority: 90), message('b')]);
    await e.engine.refresh();
    await e.engine.slotClosed(e.engine.slotMessage('home_top')!);
    expect(e.engine.slotMessage('home_top')!.id, 'b');
    await e.engine.slotClosed(e.engine.slotMessage('home_top')!, tapped: true);
    expect(e.engine.slotMessage('home_top'), isNull);
    expect(e.events, ['inapp.dismissed a']);
    final again = Engine(const [], store: e.store);
    await again.engine.load();
    expect(again.engine.messages, hasLength(2));
    expect(again.engine.slotMessage('home_top'), isNull);
    await again.engine.forget();
    expect(await e.store.read(InAppEngine.closedKey), isNull);
  });

  test('held back messages are reported once and passed over', () async {
    final e = Engine([
      message('held', priority: 90, holdout: true),
      message('b'),
    ]);
    await e.engine.refresh();
    expect(e.engine.slotMessage('home_top')!.id, 'b');
    expect(e.engine.slotMessage('home_top')!.id, 'b');
    await Future<void>.delayed(Duration.zero);
    expect(e.events, ['inapp.held held']);
  });

  test(
    'a view is reported once a session, and nothing without consent',
    () async {
      final e = Engine([message('a')]);
      await e.engine.refresh();
      final m = e.engine.slotMessage('home_top')!;
      await e.engine.slotShown(m);
      await e.engine.slotShown(m);
      e.session = 2;
      await e.engine.slotShown(m);
      expect(e.events, ['inapp.shown a', 'inapp.shown a']);
      e.consent = false;
      expect(e.engine.slotMessage('home_top'), isNull);
    },
  );

  test('slots shown together go in one report', () async {
    final server = Server();
    final c = await client(server, Now());
    final both = await Future.wait([
      seen(c, 'home_top', width: 327.6, height: 96),
      seen(c, 'home_carousel'),
      seen(c, 'Bad Id'),
    ]);
    expect(both, [true, true, false]);
    expect(server.reports.single, {
      'v': 1,
      'installId': c.installId,
      'platform': 'android',
      'sdk': 'flutter',
      'sdkVersion': sdkVersion,
      'appVersion': '3.2.0',
      'build': 'release',
      'slots': [
        {'id': 'home_carousel', 'screen': 'Home'},
        {'id': 'home_top', 'screen': 'Home', 'width': 328, 'height': 96},
      ],
    });
  });

  test('a new slot or screen is sent, a new size once a day', () async {
    final server = Server();
    final clock = Now();
    final store = MemoryStore();
    var c = await client(server, clock, store: store);
    await seen(c, 'home_top', width: 320);
    await seen(c, 'home_top', width: 600);
    expect(server.reports, hasLength(1));
    c = await client(server, clock, store: store);
    await seen(c, 'cart');
    expect(server.reports.last['slots'], hasLength(2));
    clock.at = clock.at.add(const Duration(days: 2));
    await seen(c, 'cart', screen: null);
    expect(server.reports, hasLength(3));
    expect(server.reports.last['slots'].first['screen'], 'Home');
  });

  test(
    'an unknown install is tried again, a server without slots is not',
    () async {
      final server = Server()
        ..status = 404
        ..reply = '{"error":"unknown_install"}';
      final c = await client(server, Now());
      expect(await seen(c, 'home_top'), isFalse);
      server.reply = 'not found';
      await seen(c, 'home_top');
      await seen(c, 'cart');
      expect(server.reports, hasLength(2));
    },
  );

  test('not sent without consent', () async {
    final server = Server();
    final c = await client(server, Now(), requireConsent: true);
    expect(await seen(c, 'home_top'), isFalse);
    expect(server.reports, isEmpty);
    await c.setConsent(ConsentState.granted);
    expect(await seen(c, 'home_top'), isTrue);
  });
}
