import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_flutter/ft_engage_flutter.dart';

class Server implements Transport, ReadTransport {
  Server(this.message);
  final Map<String, Object?>? message;
  final reads = <Uri>[];
  final looks = <Map<String, dynamic>>[];

  @override
  Future<TransportResponse> post(
    Uri url,
    Map<String, String> headers,
    String body,
  ) async {
    if (url.path == '/v1/app-look') {
      looks.add(jsonDecode(body) as Map<String, dynamic>);
    }
    return const TransportResponse(200, '{}');
  }

  @override
  Future<TransportResponse> get(Uri url, Map<String, String> headers) async {
    reads.add(url);
    return TransportResponse(
      200,
      jsonEncode({
        'messages': [?message],
      }),
    );
  }
}

const _close = [
  {'type': 'close'},
];

Map<String, Object?> button(
  String label, [
  Map<String, Object?> more = const {},
]) => {'type': 'button', 'label': label, 'actions': _close, ...more};

const _plain = [
  {'type': 'heading', 'text': 'Pay your bill'},
  {'type': 'text', 'text': 'Due on Friday.'},
];

const _picture = {
  'type': 'image',
  'url': 'https://cdn.example.com/a.png',
  'alt': 'Card',
};

final _everything = [
  _picture,
  {'type': 'heading', 'text': 'A long heading about your electricity bill'},
  {
    'type': 'text',
    'text':
        'Settle it before Friday to keep your discount and avoid a fee. ' * 3,
    'align': 'justify',
  },
  {'type': 'rating', 'kind': 'emoji', 'label': 'How was it?'},
  {
    'type': 'countdown',
    'until': '2030-01-01T00:00:00Z',
    'label': 'This offer ends in',
  },
  {'type': 'code', 'code': 'ELECTRICITY-DISCOUNT-2027', 'label': 'Your code'},
  button('Pay the whole bill now', {'row': 1}),
  button('Remind me on Friday', {'row': 1, 'style': 'secondary'}),
  button('No thank you', {'style': 'text', 'align': 'end'}),
];

Map<String, dynamic> design(
  List<Object?> blocks, {
  String layout = 'modal',
  Map<String, Object?> style = const {},
  int pages = 1,
}) => {
  'layout': layout,
  'adapt': 1,
  'pages': [
    for (var i = 0; i < pages; i++) {'blocks': blocks},
  ],
  'style': style,
};

final _green = ColorScheme.fromSeed(seedColor: const Color(0xFF0B7A5A));
final _greenDark = ColorScheme.fromSeed(
  seedColor: const Color(0xFF0B7A5A),
  brightness: Brightness.dark,
);

class App {
  App(this.engage, this.server);
  final FtEngage engage;
  final Server server;
}

Future<App> show(
  WidgetTester tester,
  Map<String, dynamic>? design, {
  Size size = const Size(400, 800),
  double scale = 1,
  bool rtl = false,
  bool highContrast = false,
  ThemeMode mode = ThemeMode.light,
  EngageDesign? mapped,
  InAppStyle style = const InAppStyle(),
  bool shareDesign = true,
  bool cupertino = false,
  ThemeData? theme,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final server = Server(
    design == null
        ? null
        : {
            'id': 'd1',
            'trigger': {'event': 'cart.opened'},
            'layout': 'modal',
            'title': 'Plain title',
            'body': 'Plain body',
            'maxShows': 1,
            'minHoursBetween': 0,
            'design': design,
          },
  );
  late FtEngage engage;
  await tester.runAsync(() async {
    engage = await FtEngage.init(
      publicKey: 'pk_test_abcdefghijklmnopqrstuvwxyz012345',
      endpoint: Uri.parse('https://api.example.com'),
      transport: server,
      storage: MemoryStore(),
      observeLifecycle: false,
      flushInterval: null,
      platformOverride: 'android',
      sessionTimeout: null,
      shareDesign: shareDesign,
    );
    await engage.inApp?.refresh(force: true);
  });
  addTearDown(engage.dispose);
  Widget wrap(BuildContext context, Widget? child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(
      textScaler: TextScaler.linear(scale),
      highContrast: highContrast,
    ),
    child: Directionality(
      textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
      child: EngageInApp(
        engage: engage,
        design: mapped,
        style: style,
        child: child!,
      ),
    ),
  );
  await tester.pumpWidget(
    cupertino
        ? CupertinoApp(
            theme: const CupertinoThemeData(
              brightness: Brightness.light,
              primaryColor: Color(0xFF0B7A5A),
            ),
            builder: wrap,
            home: const Text('Shop'),
          )
        : MaterialApp(
            themeMode: mode,
            theme: theme ?? ThemeData(colorScheme: _green),
            darkTheme: ThemeData(colorScheme: _greenDark),
            builder: wrap,
            home: const Scaffold(body: Text('Shop')),
          ),
  );
  await tester.runAsync(() async {
    await engage.track('cart.opened');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  });
  await tester.pumpAndSettle();
  return App(engage, server);
}

Future<void> settleLook(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 3));
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
}

Material card(WidgetTester tester) =>
    tester.widget<Material>(find.byKey(const Key('ft-in-app-d1')));

Rect rect(WidgetTester tester, String key) =>
    tester.getRect(find.byKey(Key(key)));

ButtonStyle styleOf(WidgetTester tester, int i) => tester
    .widget<ButtonStyleButton>(find.byKey(Key('ft-in-app-button-$i')))
    .style!;

Color? background(WidgetTester tester, int i) =>
    styleOf(tester, i).backgroundColor?.resolve(const {});

Color textColor(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).style!.color!;

void main() {
  for (final (mode, scheme) in [
    (ThemeMode.light, _green),
    (ThemeMode.dark, _greenDark),
  ]) {
    testWidgets('a standard theme is matched with no code, ${mode.name}', (
      tester,
    ) async {
      await show(tester, design([..._plain, button('Pay')]), mode: mode);
      expect(card(tester).color, scheme.surface);
      expect(background(tester, 2), scheme.primary);
      expect(
        styleOf(tester, 2).foregroundColor?.resolve(const {}),
        scheme.onPrimary,
      );
      expect(textColor(tester, 'ft-in-app-heading'), scheme.onSurface);
      expect(textColor(tester, 'ft-in-app-text'), scheme.onSurfaceVariant);
    });
  }

  testWidgets('the campaign beats the mapping, which beats the theme', (
    tester,
  ) async {
    const mapped = EngageDesign(
      primary: Color(0xFF6A1B9A),
      radius: 12,
      buttonRadius: 2,
      dark: EngageDesignColors(primary: Color(0xFFCE93D8)),
    );
    await show(tester, design([button('Pay')]), mapped: mapped);
    expect(background(tester, 0), const Color(0xFF6A1B9A));
    expect(card(tester).borderRadius, BorderRadius.circular(12));
    expect(
      styleOf(tester, 0).shape?.resolve(const {}),
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(2)),
    );
  });

  testWidgets('a mapping can differ in dark mode', (tester) async {
    await show(
      tester,
      design([button('Pay')]),
      mode: ThemeMode.dark,
      mapped: const EngageDesign(
        primary: Color(0xFF6A1B9A),
        dark: EngageDesignColors(primary: Color(0xFFCE93D8)),
      ),
    );
    expect(background(tester, 0), const Color(0xFFCE93D8));
  });

  testWidgets('InAppStyle still counts, and a campaign colour beats it', (
    tester,
  ) async {
    await show(
      tester,
      design(
        [button('Pay')],
        style: {'accent': '#004D40', 'buttonText': '#FFFFFF'},
      ),
      style: const InAppStyle(
        background: Color(0xFFFFF8E1),
        button: Colors.pink,
      ),
    );
    expect(card(tester).color, const Color(0xFFFFF8E1));
    expect(background(tester, 0), const Color(0xFF004D40));
  });

  testWidgets('a Cupertino app is matched too', (tester) async {
    await show(tester, design([..._plain, button('Pay')]), cupertino: true);
    expect(background(tester, 2), const Color(0xFF0B7A5A));
    expect(tester.takeException(), isNull);
  });

  for (final layout in ['modal', 'sheet', 'fullscreen', 'banner', 'carousel']) {
    for (final size in const [Size(320, 568), Size(640, 320)]) {
      for (final rtl in [false, true]) {
        testWidgets('$layout fits ${size.width.toInt()}x'
            '${size.height.toInt()} at 200 percent, rtl $rtl', (tester) async {
          await show(
            tester,
            design(
              _everything,
              layout: layout,
              pages: layout == 'carousel' ? 3 : 1,
            ),
            size: size,
            scale: 2,
            rtl: rtl,
          );
          expect(tester.takeException(), isNull);
          final box = rect(tester, 'ft-in-app-d1');
          expect(box.left, greaterThanOrEqualTo(0));
          expect(box.right, lessThanOrEqualTo(size.width));
          expect(box.top, greaterThanOrEqualTo(0));
          expect(box.bottom, lessThanOrEqualTo(size.height));
          final close = rect(tester, 'ft-in-app-close');
          expect(close.width, greaterThanOrEqualTo(48));
          expect(close.height, greaterThanOrEqualTo(48));
          expect(close.center.dx < box.center.dx, rtl);
          for (final i in [6, 7, 8]) {
            final b = find.byKey(Key('ft-in-app-button-$i'));
            await tester.ensureVisible(b);
            await tester.pumpAndSettle();
            expect(tester.getSize(b).height, greaterThanOrEqualTo(48));
          }
          expect(rect(tester, 'ft-in-app-close'), close);
          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  testWidgets('a row sits side by side, and stacks for large text', (
    tester,
  ) async {
    final row = design([
      button('Pay', {'row': 1}),
      button('Later', {'row': 1}),
    ]);
    await show(tester, row);
    expect(
      rect(tester, 'ft-in-app-button-0').top,
      rect(tester, 'ft-in-app-button-1').top,
    );
  });

  for (final (name, scale, labels) in [
    ('large text', 1.5, ['Pay', 'Later']),
    ('long labels', 1.0, ['Pay the whole amount now', 'Remind me on Friday']),
  ]) {
    testWidgets('a row of buttons stacks for $name', (tester) async {
      await show(
        tester,
        design([
          for (final l in labels) button(l, {'row': 1}),
        ]),
        scale: scale,
      );
      expect(
        rect(tester, 'ft-in-app-button-1').top,
        greaterThan(rect(tester, 'ft-in-app-button-0').bottom),
      );
    });
  }

  testWidgets('alignment follows the reading direction', (tester) async {
    await show(
      tester,
      design([
        {'type': 'text', 'text': 'Hi', 'align': 'end'},
        button('Go', {'align': 'start'}),
      ]),
      rtl: true,
    );
    final box = rect(tester, 'ft-in-app-d1');
    expect(
      tester.widget<Text>(find.byKey(const Key('ft-in-app-text'))).textAlign,
      TextAlign.end,
    );
    final go = rect(tester, 'ft-in-app-button-1');
    expect(go.width, lessThan(box.width / 2));
    expect(go.center.dx, greaterThan(box.center.dx));
  });

  for (final (layout, size, width) in [
    ('modal', Size(360, 800), 328.0),
    ('modal', Size(700, 800), 480.0),
    ('modal', Size(1200, 800), 560.0),
    ('sheet', Size(360, 800), 360.0),
    ('sheet', Size(700, 800), 560.0),
    ('banner', Size(1200, 800), 420.0),
    ('fullscreen', Size(1200, 800), 720.0),
    ('fullscreen', Size(700, 800), 700.0),
  ]) {
    testWidgets('$layout is $width wide on a ${size.width} window', (
      tester,
    ) async {
      await show(tester, design(_plain, layout: layout), size: size);
      expect(rect(tester, 'ft-in-app-d1').width, width);
    });
  }

  testWidgets('a short screen puts the picture beside the text', (
    tester,
  ) async {
    await show(
      tester,
      design([_picture, ..._plain]),
      size: const Size(780, 360),
    );
    final picture = rect(tester, 'ft-in-app-image');
    final heading = rect(tester, 'ft-in-app-heading');
    expect(picture.right, lessThan(heading.left));
  });

  testWidgets('a banner on a short screen keeps two lines, then more', (
    tester,
  ) async {
    await show(
      tester,
      design([
        {'type': 'text', 'text': 'A long notice about your account. ' * 12},
      ], layout: 'banner'),
      size: const Size(640, 320),
    );
    final before = rect(tester, 'ft-in-app-text').height;
    await tester.tap(find.byKey(const Key('ft-in-app-more')));
    await tester.pumpAndSettle();
    expect(rect(tester, 'ft-in-app-text').height, greaterThan(before));
    expect(find.byKey(const Key('ft-in-app-more')), findsNothing);
  });

  testWidgets('a carousel is swiped the other way right to left', (
    tester,
  ) async {
    final pages = {
      'layout': 'carousel',
      'adapt': 1,
      'pages': [
        for (final t in ['One', 'Two'])
          {
            'blocks': [
              {'type': 'heading', 'text': t},
            ],
          },
      ],
    };
    await show(tester, pages, rtl: true);
    await tester.fling(find.text('One'), const Offset(300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Two'), findsOneWidget);
  });

  testWidgets('an open message follows the theme', (tester) async {
    await show(tester, design(_plain), mode: ThemeMode.system);
    expect(card(tester).color, _green.surface);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpAndSettle();
    expect(card(tester).color, _greenDark.surface);
  });

  testWidgets('the feed request says adaptive designs can be drawn', (
    tester,
  ) async {
    final app = await show(tester, design(_plain));
    expect(app.server.reads.first.queryParameters['renderer'], '2');
  });

  testWidgets('the app look is reported from the theme and the mapping', (
    tester,
  ) async {
    final app = await show(
      tester,
      design(_plain),
      scale: 1.6,
      rtl: true,
      mapped: const EngageDesign(radius: 12, font: 'Sora'),
    );
    expect(app.server.looks, isEmpty);
    await settleLook(tester);
    final look = app.server.looks.single;
    expect(
      look.keys.toSet().difference({
        'v',
        'installId',
        'platform',
        'sdk',
        'sdkVersion',
        'appVersion',
        'build',
        'schemes',
        'type',
        'shape',
        'button',
        'sources',
      }),
      isEmpty,
    );
    expect(look['sdk'], 'flutter');
    expect(look['platform'], 'android');
    expect(look['build'], 'debug');
    expect(look['schemes']['dark'], isNull);
    expect(
      look['schemes']['light']['primary'],
      hexColor(_green.primary.toARGB32()),
    );
    expect(
      look['schemes']['light']['surface'],
      hexColor(_green.surface.toARGB32()),
    );
    expect(look['type'], {'family': 'Sora', 'baseSize': 14});
    expect(look['shape'], {'card': 12});
    expect(look['sources']['primary'], 'auto');
    expect(look['sources']['card'], 'mapped');
    for (final word in ['textScale', 'contrast', 'rtl', 'width', 'Pay your']) {
      expect(jsonEncode(look), isNot(contains(word)));
    }
  });

  testWidgets('nothing is reported with shareDesign off, and it still adapts', (
    tester,
  ) async {
    final app = await show(tester, design(_plain), shareDesign: false);
    await settleLook(tester);
    expect(app.server.looks, isEmpty);
    expect(card(tester).color, _green.surface);
  });

  testWidgets('nothing is reported while high contrast is on', (tester) async {
    final app = await show(tester, design(_plain), highContrast: true);
    await settleLook(tester);
    expect(app.server.looks, isEmpty);
  });
}
