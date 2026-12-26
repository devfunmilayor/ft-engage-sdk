import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_flutter/ft_engage_flutter.dart';

class Server implements Transport, ReadTransport {
  Server(this.messages);
  List<Object?> messages;
  bool offline = false;
  final slots = <Map<String, dynamic>>[];
  final events = <Map<String, dynamic>>[];

  @override
  Future<TransportResponse> post(
    Uri url,
    Map<String, String> headers,
    String body,
  ) async {
    if (offline) throw const TransportException('offline');
    final json = jsonDecode(body) as Map<String, dynamic>;
    if (url.path == '/v1/slots') slots.add(json);
    for (final e in (json['events'] ?? json['batch'] ?? const []) as List) {
      events.add(e as Map<String, dynamic>);
    }
    return const TransportResponse(200, '{}');
  }

  @override
  Future<TransportResponse> get(Uri url, Map<String, String> headers) async {
    if (offline) throw const TransportException('offline');
    return TransportResponse(200, jsonEncode({'messages': messages}));
  }
}

Map<String, Object?> message(
  String id, {
  int priority = 50,
  String layout = 'banner',
  bool adaptive = true,
  List<Object?>? pages,
}) => {
  'id': id,
  'trigger': {'event': 'app.opened'},
  'layout': 'banner',
  'title': id,
  'body': 'b',
  'slot': 'home_top',
  'priority': priority,
  'design': {
    'layout': layout,
    'adapt': ?adaptive ? 1 : null,
    'pages':
        pages ??
        [
          {
            'blocks': [
              {'type': 'heading', 'text': 'Offer $id'},
              {
                'type': 'button',
                'label': 'Open',
                'actions': [
                  {'type': 'openScreen', 'route': '/cards'},
                ],
              },
            ],
          },
        ],
  },
};

final slot = find.byType(EngageSlot, skipOffstage: false);

Future<FtEngage> start(
  WidgetTester tester,
  Server server,
  MemoryStore store,
) async {
  late FtEngage engage;
  await tester.runAsync(() async {
    engage = await FtEngage.init(
      publicKey: 'pk_test_abcdefghijklmnopqrstuvwxyz012345',
      endpoint: Uri.parse('https://api.example.com'),
      transport: server,
      storage: store,
      observeLifecycle: false,
      flushInterval: null,
      platformOverride: 'android',
    );
    await engage.inApp?.refresh(force: true);
  });
  addTearDown(engage.dispose);
  return engage;
}

Widget app(FtEngage engage, {List<String>? opened, Widget? body}) =>
    MaterialApp(
      builder: (context, child) => EngageInApp(
        engage: engage,
        onEngageAction: (a) async {
          opened?.add(a.resolvedRoute ?? '');
          return true;
        },
        child: child!,
      ),
      home: Scaffold(
        body:
            body ??
            ListView(
              children: [
                EngageSlot(engage: engage, id: 'home_top', screen: 'Home'),
                const Text('Below'),
              ],
            ),
      ),
    );

/// Lets the engine's writes, the report's delay and the view check run.
Future<void> settle(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 1));
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
}

Future<List<String>> inApp(
  WidgetTester tester,
  FtEngage engage,
  Server server,
) async {
  unawaited(engage.flush());
  await settle(tester);
  return [
    for (final e in server.events)
      if ('${e['name']}'.startsWith('inapp.'))
        '${e['name']} ${e['props']['message']}',
  ];
}

void main() {
  testWidgets('empty takes no space and is still reported', (tester) async {
    final server = Server([]);
    final engage = await start(tester, server, MemoryStore());
    await tester.pumpWidget(app(engage));
    await settle(tester);
    expect(tester.getSize(slot).height, 0);
    expect(tester.getTopLeft(find.text('Below')).dy, 0);
    expect(server.slots.single['slots'], [
      {'id': 'home_top', 'screen': 'Home', 'width': 800},
    ]);
    expect(server.slots.single['sdk'], 'flutter');
  });

  testWidgets('draws in place, reports the view, never pops up', (
    tester,
  ) async {
    final server = Server([message('low', priority: 1), message('high')]);
    final engage = await start(tester, server, MemoryStore());
    await tester.pumpWidget(app(engage));
    await tester.runAsync(() => engage.track('app.opened'));
    await settle(tester);
    expect(find.text('Offer high'), findsOneWidget);
    expect(find.text('Offer low'), findsNothing);
    expect(find.byKey(const Key('ft-in-app-barrier')), findsNothing);
    expect(
      tester.getTopLeft(find.text('Below')).dy,
      tester.getSize(slot).height,
    );
    expect(await inApp(tester, engage, server), ['inapp.shown high']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a tap uses the app\'s handler and closes for good', (
    tester,
  ) async {
    final opened = <String>[];
    final server = Server([message('a', priority: 90), message('b')]);
    final store = MemoryStore();
    final engage = await start(tester, server, store);
    await tester.pumpWidget(app(engage, opened: opened));
    await settle(tester);
    await tester.tap(find.text('Open'));
    await settle(tester);
    expect(opened, ['/cards']);
    expect(find.text('Offer a'), findsNothing);
    expect(find.text('Offer b'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ft-in-app-close')));
    await settle(tester);
    expect(tester.getSize(slot).height, 0);
    expect(await inApp(tester, engage, server), [
      'inapp.shown a',
      'inapp.clicked a',
      'inapp.shown b',
      'inapp.dismissed b',
    ]);
  });

  testWidgets('cached content is there on the first frame, offline', (
    tester,
  ) async {
    final store = MemoryStore();
    await start(tester, Server([message('a')]), store);
    final server = Server([])..offline = true;
    final engage = await start(tester, server, store);
    await tester.pumpWidget(app(engage));
    expect(find.text('Offer a'), findsOneWidget);
    final below = tester.getTopLeft(find.text('Below'));
    await settle(tester);
    expect(tester.getTopLeft(find.text('Below')), below);
  });

  testWidgets('new content appears with no app change, consent no removes it', (
    tester,
  ) async {
    final server = Server([]);
    final engage = await start(tester, server, MemoryStore());
    await tester.pumpWidget(app(engage));
    server.messages = [message('a')];
    await tester.runAsync(() => engage.inApp!.refresh(force: true));
    await tester.pump();
    expect(find.text('Offer a'), findsOneWidget);
    await tester.runAsync(() => engage.setConsent(ConsentState.denied));
    await tester.pump();
    expect(find.text('Offer a'), findsNothing);
    await settle(tester);
  });

  for (final adaptive in [true, false]) {
    testWidgets(
      'a carousel turns its pages${adaptive ? '' : ', saved without adapt'}',
      (tester) async {
        final server = Server([
          message(
            'c',
            layout: 'carousel',
            adaptive: adaptive,
            pages: [
              for (final t in ['One', 'Two'])
                {
                  'blocks': [
                    {'type': 'heading', 'text': t},
                  ],
                },
            ],
          ),
        ]);
        final engage = await start(tester, server, MemoryStore());
        await tester.pumpWidget(app(engage));
        await settle(tester);
        expect(find.byKey(const Key('ft-in-app-dots')), findsOneWidget);
        await tester.fling(find.text('One'), const Offset(-300, 0), 1000);
        await settle(tester);
        expect(find.text('Two'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('a slot off screen is not counted, and fits a row', (
    tester,
  ) async {
    final server = Server([message('a')]);
    final engage = await start(tester, server, MemoryStore());
    await tester.pumpWidget(
      app(
        engage,
        body: SingleChildScrollView(
          child: Column(
            children: [
              const SizedBox(height: 900),
              Row(
                children: [EngageSlot(engage: engage, id: 'home_top')],
              ),
            ],
          ),
        ),
      ),
    );
    await settle(tester);
    expect(await inApp(tester, engage, server), isEmpty);
    expect(tester.getSize(slot).width, 360);
    await tester.drag(
      find.byType(SingleChildScrollView).first,
      const Offset(0, -900),
    );
    await settle(tester);
    expect(await inApp(tester, engage, server), ['inapp.shown a']);
    expect(tester.takeException(), isNull);
  });
}
