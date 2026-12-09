import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_flutter/ft_engage_flutter.dart';

Map<String, dynamic> fixture(String name) =>
    jsonDecode(
          File('../contracts/fixtures/valid/$name.json').readAsStringSync(),
        )
        as Map<String, dynamic>;

class Feed implements Transport, ReadTransport {
  Feed(this.messages);

  final List<Map<String, Object?>> messages;
  final List<(Uri, String)> posts = [];

  @override
  Future<TransportResponse> post(
    Uri url,
    Map<String, String> headers,
    String body,
  ) async {
    posts.add((url, body));
    return const TransportResponse(200, '{}');
  }

  @override
  Future<TransportResponse> get(Uri url, Map<String, String> headers) async =>
      TransportResponse(200, jsonEncode({'messages': messages}));
}

Map<String, Object?> message(
  Map<String, dynamic> design, [
  Map<String, Object?> extra = const {},
]) => {
  'id': 'd1',
  'trigger': {'event': 'cart.opened'},
  'layout': 'modal',
  'title': 'Plain title',
  'body': 'Plain body',
  'delaySeconds': 0,
  'maxShows': 1,
  'minHoursBetween': 0,
  'design': design,
  ...extra,
};

final stores = <FtEngage, MemoryStore>{};

class Harness {
  Harness(this.engage, this.actions, this.custom, this.legacy);
  final FtEngage engage;
  final List<EngageAction> actions;
  final List<(Map<String, Object?>, EngageCustomMessage)> custom;
  final List<Uri> legacy;
}

Future<Harness> start(
  WidgetTester tester,
  Map<String, Object?> msg, {
  ThemeMode mode = ThemeMode.light,
  bool engageActions = true,
}) async {
  final actions = <EngageAction>[];
  final custom = <(Map<String, Object?>, EngageCustomMessage)>[];
  final legacy = <Uri>[];
  late FtEngage engage;
  final store = MemoryStore();
  await tester.runAsync(() async {
    engage = await FtEngage.init(
      publicKey: 'pk_test_abcdefghijklmnopqrstuvwxyz012345',
      endpoint: Uri.parse('https://api.example.com'),
      transport: Feed([msg]),
      storage: store,
      observeLifecycle: false,
      flushInterval: null,
      platformOverride: 'android',
      sessionTimeout: null,
    );
    await engage.inApp?.refresh(force: true);
  });
  stores[engage] = store;
  await tester.pumpWidget(
    MaterialApp(
      themeMode: mode,
      theme: ThemeData.light(),
      darkTheme: ThemeData.dark(),
      builder: (context, child) => EngageInApp(
        key: ValueKey(engage),
        engage: engage,
        // ignore: deprecated_member_use
        onAction: engageActions ? null : legacy.add,
        onEngageAction: engageActions
            ? (a) {
                actions.add(a);
                return true;
              }
            : null,
        onCustom: (payload, handle) => custom.add((payload, handle)),
        child: child!,
      ),
      home: const Scaffold(body: Text('Shop')),
    ),
  );
  return Harness(engage, actions, custom, legacy);
}

Future<void> trigger(WidgetTester tester, FtEngage engage) async {
  await tester.runAsync(() async {
    await engage.track('cart.opened');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  });
  await tester.pumpAndSettle();
}

Future<List<(String, Object?)>> events(
  WidgetTester tester,
  FtEngage engage,
) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
  final store = stores[engage]!;
  final out = <(String, Object?)>[];
  for (final raw in await store.head(await store.length())) {
    final j = jsonDecode(raw) as Map<String, dynamic>;
    final name = j['name'] as String;
    final props = (j['props'] as Map<String, dynamic>?) ?? const {};
    out.add((
      name,
      name.startsWith('inapp.') ? props['message'] : props['value'],
    ));
  }
  return out;
}

List<String> reactions(List<(String, Object?)> all) => [
  for (final e in all)
    if (e.$1.startsWith('inapp.')) e.$1,
];

void main() {
  final copied = <String>[];

  void mockClipboard(WidgetTester tester) {
    copied.clear();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
  }

  testWidgets(
    'a modal draws its blocks, and a button runs its actions in order',
    (tester) async {
      final h = await start(tester, message(fixture('inappdesign_modal')));
      await trigger(tester, h.engage);
      expect(find.text('Meet Gold'), findsOneWidget);
      expect(find.text('No fees for a year.'), findsOneWidget);
      expect(find.byKey(const Key('ft-in-app-image')), findsOneWidget);
      expect(find.byKey(const Key('ft-in-app-barrier')), findsOneWidget);
      await tester.tap(find.byKey(const Key('ft-in-app-button-3')));
      await tester.pumpAndSettle();
      expect(h.actions.map((a) => a.type), [EngageActionType.openScreen]);
      expect(h.actions.single.resolvedRoute, '/cards/gold');
      expect(find.text('Meet Gold'), findsNothing);
      final all = await events(tester, h.engage);
      expect(
        all.map((e) => e.$1),
        containsAllInOrder(['inapp.shown', 'gold.tapped']),
      );
      expect(reactions(all), ['inapp.shown', 'inapp.clicked']);
      h.engage.dispose();
    },
  );

  testWidgets('a close-only button is a dismissal, not a click', (
    tester,
  ) async {
    final h = await start(tester, message(fixture('inappdesign_modal')));
    await trigger(tester, h.engage);
    await tester.tap(find.byKey(const Key('ft-in-app-button-4')));
    await tester.pumpAndSettle();
    expect(find.text('Meet Gold'), findsNothing);
    expect(h.actions, isEmpty);
    expect(reactions(await events(tester, h.engage)), [
      'inapp.shown',
      'inapp.dismissed',
    ]);
    h.engage.dispose();
  });

  testWidgets('actions reach your app in the order the console set', (
    tester,
  ) async {
    final design = {
      'layout': 'modal',
      'pages': [
        {
          'blocks': [
            {
              'type': 'button',
              'label': 'Go',
              'actions': [
                {
                  'type': 'openScreen',
                  'route': '/a/:id',
                  'params': {'id': '7'},
                },
                {'type': 'deepLink', 'url': 'myapp://b'},
                {'type': 'openChat'},
              ],
            },
          ],
        },
      ],
    };
    final h = await start(tester, message(design));
    await trigger(tester, h.engage);
    await tester.tap(find.byKey(const Key('ft-in-app-button-0')));
    await tester.pumpAndSettle();
    expect(h.actions.map((a) => a.type), [
      EngageActionType.openScreen,
      EngageActionType.deepLink,
      EngageActionType.openChat,
    ]);
    expect(h.actions.first.resolvedRoute, '/a/7');
    h.engage.dispose();
  });

  testWidgets(
    'a carousel pages by swipe and by button, with dots, a rating, a countdown and a code',
    (tester) async {
      mockClipboard(tester);
      final h = await start(tester, message(fixture('inappdesign_carousel')));
      await trigger(tester, h.engage);
      expect(find.byKey(const Key('ft-in-app-dots')), findsOneWidget);
      expect(find.text('One'), findsOneWidget);
      await tester.fling(find.text('One'), const Offset(-300, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text('Two'), findsOneWidget);
      await tester.fling(find.text('Two'), const Offset(300, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text('One'), findsOneWidget);
      await tester.fling(find.text('One'), const Offset(-300, 0), 1000);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ft-in-app-button-3')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ft-in-app-countdown')), findsOneWidget);
      expect(find.text('GOLD25'), findsOneWidget);
      expect(find.textContaining('Ends in'), findsOneWidget);

      await tester.tap(find.byKey(const Key('ft-in-app-rating-4')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('ft-in-app-code-copy')));
      await tester.pump();
      expect(copied, ['GOLD25']);
      await tester.tap(find.byKey(const Key('ft-in-app-button-3')));
      await tester.pumpAndSettle();
      expect(find.text('GOLD25'), findsNothing);
      expect(copied, ['GOLD25', 'GOLD25']);
      final all = await events(tester, h.engage);
      expect(all, contains(('nps.rated', 4)));
      expect(reactions(all), ['inapp.shown', 'inapp.clicked']);
      h.engage.dispose();
    },
  );

  testWidgets('a tappable image runs the hotspot actions', (tester) async {
    final h = await start(
      tester,
      message(fixture('inappdesign_image_hotspots')),
    );
    await trigger(tester, h.engage);
    expect(find.byKey(const Key('ft-in-app-hotspot-0')), findsOneWidget);
    await tester.tap(find.byKey(const Key('ft-in-app-hotspot-1')));
    await tester.pumpAndSettle();
    expect(h.actions.single.type, EngageActionType.pushPermission);
    expect(find.byKey(const Key('ft-in-app-hotspot-0')), findsNothing);
    h.engage.dispose();
  });

  testWidgets(
    'a custom design goes to your app, and its taps are still counted',
    (tester) async {
      final h = await start(tester, message(fixture('inappdesign_custom')));
      await trigger(tester, h.engage);
      expect(h.custom.length, 1);
      expect(h.custom.single.$1['kind'], 'survey');
      expect(find.text('Fallback'), findsNothing);
      expect(find.byKey(const Key('ft-in-app-d1')), findsNothing);
      h.custom.single.$2.tapped();
      await tester.pump();
      expect(reactions(await events(tester, h.engage)), [
        'inapp.shown',
        'inapp.clicked',
      ]);
      h.engage.dispose();
    },
  );

  testWidgets('a banner has no barrier and can hide its close button', (
    tester,
  ) async {
    final h = await start(tester, message(fixture('inappdesign_banner')));
    await trigger(tester, h.engage);
    expect(find.byKey(const Key('ft-in-app-barrier')), findsNothing);
    expect(find.byKey(const Key('ft-in-app-close')), findsNothing);
    final height =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    expect(
      tester.getTopLeft(find.text('Top up and win')).dy,
      greaterThan(height / 2),
    );
    h.engage.dispose();
  });

  for (final layout in ['sheet', 'fullscreen', 'image', 'modal']) {
    testWidgets(
      'the $layout layout draws its page and closes with the close button',
      (tester) async {
        final design = {
          'layout': layout,
          'pages': [
            {
              'blocks': [
                {'type': 'heading', 'text': 'Hello $layout'},
                {'type': 'divider'},
                {'type': 'spacer', 'size': 12},
                {'type': 'text', 'text': 'Body'},
              ],
            },
          ],
          'style': {'animation': 'none', 'dismissOnTapOutside': false},
        };
        final h = await start(tester, message(design));
        await trigger(tester, h.engage);
        expect(find.text('Hello $layout'), findsOneWidget);
        await tester.tap(find.byKey(const Key('ft-in-app-close')));
        await tester.pumpAndSettle();
        expect(find.text('Hello $layout'), findsNothing);
        expect(reactions(await events(tester, h.engage)), [
          'inapp.shown',
          'inapp.dismissed',
        ]);
        h.engage.dispose();
      },
    );
  }

  testWidgets(
    'tapping the dimmed area closes a card unless the design turns it off',
    (tester) async {
      final design = {
        'layout': 'modal',
        'pages': [
          {
            'blocks': [
              {'type': 'text', 'text': 'Stay'},
            ],
          },
        ],
        'style': {'dismissOnTapOutside': false, 'overlay': 0.2},
      };
      final h = await start(tester, message(design));
      await trigger(tester, h.engage);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.text('Stay'), findsOneWidget);
      h.engage.dispose();
    },
  );

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets(
      'without colours in the design it follows the ${mode.name} theme, and with them it does not',
      (tester) async {
        Future<Color?> card(Map<String, dynamic> design) async {
          final h = await start(tester, message(design), mode: mode);
          await trigger(tester, h.engage);
          final color = tester
              .widget<Material>(find.byKey(const Key('ft-in-app-d1')))
              .color;
          h.engage.dispose();
          return color;
        }

        final plain = {
          'layout': 'modal',
          'pages': [
            {
              'blocks': [
                {'type': 'text', 'text': 'x'},
              ],
            },
          ],
          'style': {'animation': 'none'},
        };
        final themed = await card(plain);
        final scheme = mode == ThemeMode.dark
            ? ThemeData.dark().colorScheme
            : ThemeData.light().colorScheme;
        expect(themed, scheme.surfaceContainerHigh);
        final own = await card({
          ...plain,
          'style': {'animation': 'none', 'background': '#112233'},
        });
        expect(own, const Color(0xFF112233));
      },
    );
  }

  testWidgets(
    'a message in the holdout is never shown and is reported held once',
    (tester) async {
      final h = await start(
        tester,
        message(fixture('inappdesign_modal'), {'holdout': true}),
      );
      await trigger(tester, h.engage);
      await trigger(tester, h.engage);
      expect(find.text('Meet Gold'), findsNothing);
      expect(find.text('Plain title'), findsNothing);
      final r = reactions(await events(tester, h.engage));
      expect(r, ['inapp.held']);
      h.engage.dispose();
    },
  );

  testWidgets(
    'a design this version cannot draw falls back to the plain card',
    (tester) async {
      final h = await start(
        tester,
        message(
          {'layout': 'hologram', 'pages': []},
          {'buttonLabel': 'Go', 'actionUrl': '/cards'},
        ),
      );
      await trigger(tester, h.engage);
      expect(find.text('Plain title'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ft-in-app-action')));
      await tester.pumpAndSettle();
      expect(h.actions.single.type, EngageActionType.openScreen);
      expect(h.actions.single.route, '/cards');
      h.engage.dispose();
    },
  );

  testWidgets('the older onAction still receives links, and now screens too', (
    tester,
  ) async {
    final h = await start(
      tester,
      message(
        {'layout': 'hologram', 'pages': []},
        {'buttonLabel': 'Go', 'actionUrl': '/cards'},
      ),
      engageActions: false,
    );
    await trigger(tester, h.engage);
    await tester.tap(find.byKey(const Key('ft-in-app-action')));
    await tester.pumpAndSettle();
    expect(h.legacy, [Uri.parse('/cards')]);
    h.engage.dispose();
  });

  test(
    'registerScreens tells the server which screens the app can open',
    () async {
      final feed = Feed(const []);
      final engage = await FtEngage.init(
        publicKey: 'pk_test_abcdefghijklmnopqrstuvwxyz012345',
        endpoint: Uri.parse('https://api.example.com'),
        transport: feed,
        storage: MemoryStore(),
        observeLifecycle: false,
        flushInterval: null,
        platformOverride: 'android',
        sessionTimeout: null,
      );
      expect(
        await engage.registerScreens(const [
          EngageScreen(route: '/cards', name: 'Cards'),
          EngageScreen(route: '/transfer/:id', name: 'Transfer'),
        ]),
        isTrue,
      );
      final sent = feed.posts
          .where((p) => p.$1.path == '/v1/app/routes')
          .toList();
      expect(sent.length, 1);
      expect(jsonDecode(sent.single.$2), {
        'routes': [
          {'route': '/cards', 'name': 'Cards'},
          {'route': '/transfer/:id', 'name': 'Transfer'},
        ],
      });
      engage.dispose();
    },
  );
}
