import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_flutter/ft_engage_flutter.dart';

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

const _button = {
  'type': 'button',
  'label': 'Buy now',
  'actions': [
    {'type': 'close'},
  ],
};

Map<String, dynamic> design(
  String layout, {
  Map<String, Object?>? buttonBox,
  Map<String, Object?>? textBox,
  bool adapt = false,
}) => {
  'layout': layout,
  if (adapt) 'adapt': 1,
  'pages': [
    {
      'blocks': [
        {
          'type': 'heading',
          'text': 'Hi',
          'box': ?textBox == null ? null : {'phone': textBox},
        },
        {
          ..._button,
          'box': ?buttonBox == null ? null : {'phone': buttonBox},
        },
        _button,
        {
          'type': 'divider',
          'box': {
            'phone': {'widthPct': 50, 'height': 4},
          },
        },
      ],
    },
  ],
};

Future<(Size, Size, Size)> draw(
  WidgetTester tester,
  Map<String, dynamic> d,
) async {
  final h = await start(tester, message(d));
  await trigger(tester, h.engage);
  expect(tester.takeException(), isNull);
  return (
    tester.getSize(find.byKey(const Key('ft-in-app-button-1'))),
    tester.getSize(find.byKey(const Key('ft-in-app-button-2'))),
    tester.getSize(find.byKey(const Key('ft-in-app-heading'))),
  );
}

void main() {
  for (final adapt in [false, true]) {
    for (final layout in ['modal', 'banner', 'sheet', 'fullscreen']) {
      testWidgets('$layout ${adapt ? 'adaptive' : 'saved'}: one part changes '
          'size and the others keep theirs', (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final plain = await draw(tester, design(layout, adapt: adapt));
        await tester.pumpWidget(const SizedBox());
        final sized = await draw(
          tester,
          design(layout, adapt: adapt, buttonBox: {'width': 150, 'height': 90}),
        );
        expect(sized.$1, const Size(150, 90));
        expect(sized.$2, plain.$2);
        expect(sized.$3, plain.$3);
      });
    }
  }

  testWidgets('a height alone leaves a button as wide as it was', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final plain = await draw(tester, design('modal'));
    await tester.pumpWidget(const SizedBox());
    final sized = await draw(
      tester,
      design('modal', buttonBox: {'height': 70}),
    );
    expect(sized.$1, Size(plain.$1.width, 70));
  });

  testWidgets('a small phone with large text never overflows', (tester) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final sized = await draw(
      tester,
      design(
        'modal',
        buttonBox: {'width': 1600, 'height': 20},
        textBox: {'width': 24, 'height': 12},
      ),
    );
    expect(sized.$1.width, lessThanOrEqualTo(320));
    expect(sized.$1.height, greaterThanOrEqualTo(40));
    expect(sized.$3.width, lessThanOrEqualTo(24));
  });
}
