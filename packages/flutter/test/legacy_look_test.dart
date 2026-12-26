import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_flutter/ft_engage_flutter.dart';

// Designs saved without `adapt: 1` must be drawn exactly as 0.39.0 drew them.
// `legacy_look.json` was recorded on 0.39.0; do not record it again to make
// this test pass. `UPDATE_LEGACY_LOOK=1` records it, and `--dart-define
// PIXELS=true --update-goldens` writes screenshots to compare two checkouts.
const _pixels = bool.fromEnvironment('PIXELS');
final _record = Platform.environment['UPDATE_LEGACY_LOOK'] == '1';

class Feed implements Transport, ReadTransport {
  Feed(this.message);
  final Map<String, Object?> message;

  @override
  Future<TransportResponse> post(
    Uri url,
    Map<String, String> headers,
    String body,
  ) async => const TransportResponse(200, '{}');

  @override
  Future<TransportResponse> get(Uri url, Map<String, String> headers) async =>
      TransportResponse(
        200,
        jsonEncode({
          'messages': [message],
        }),
      );
}

Map<String, dynamic> _fixture(String name) =>
    jsonDecode(
          File(
            '../contracts/fixtures/valid/inappdesign_$name.json',
          ).readAsStringSync(),
        )
        as Map<String, dynamic>;

Map<String, dynamic> _mixed({
  String layout = 'modal',
  Map<String, Object?> style = const {},
  Map<String, Object?> extra = const {},
}) => {
  'layout': layout,
  ...extra,
  'pages': [
    {
      'blocks': [
        {'type': 'heading', 'text': 'Pay your bill today', 'align': 'end'},
        {'type': 'text', 'text': 'Due on Friday.', 'align': 'justify'},
        {'type': 'divider'},
        {'type': 'rating', 'label': 'How was it?'},
        {'type': 'code', 'code': 'GOLD25', 'label': 'Code'},
        {
          'type': 'button',
          'label': 'Pay',
          'row': 1,
          'actions': [
            {'type': 'close'},
          ],
        },
        {
          'type': 'button',
          'label': 'Later',
          'row': 1,
          'style': 'secondary',
          'actions': [
            {'type': 'close'},
          ],
        },
        {
          'type': 'button',
          'label': 'Never',
          'style': 'text',
          'actions': [
            {'type': 'close'},
          ],
        },
      ],
    },
  ],
  'style': style,
};

class Case {
  const Case(
    this.name,
    this.design, {
    this.size = const Size(400, 800),
    this.dark = false,
    this.scale = 1,
    this.rtl = false,
    this.style = const InAppStyle(),
  });
  final String name;
  final Map<String, dynamic>? design;
  final Size size;
  final bool dark;
  final double scale;
  final bool rtl;
  final InAppStyle style;
}

const _colours = {
  'background': '#101820',
  'text': '#F2F2F2',
  'accent': '#FFB400',
  'buttonText': '#000000',
  'radius': 6,
};

final _cases = [
  for (final name in ['modal', 'banner', 'carousel', 'image_hotspots'])
    for (final dark in [false, true])
      Case('${name}_${dark ? 'dark' : 'light'}', _fixture(name), dark: dark),
  for (final layout in ['modal', 'sheet', 'fullscreen', 'banner']) ...[
    Case('mixed_$layout', _mixed(layout: layout)),
    Case(
      'mixed_${layout}_narrow_large_rtl',
      _mixed(layout: layout),
      size: const Size(360, 780),
      scale: 1.3,
      rtl: true,
      dark: true,
    ),
    Case(
      'mixed_${layout}_wide',
      _mixed(layout: layout, style: _colours),
      size: const Size(1000, 700),
    ),
  ],
  Case(
    'background_only',
    _mixed(style: {'background': '#FFFFFF'}),
    dark: true,
  ),
  Case(
    'developer_style',
    _mixed(),
    style: const InAppStyle(button: Colors.teal, radius: 4),
  ),
  Case('unknown_adapt_version', _mixed(extra: {'adapt': 2})),
  const Case('plain_card', null),
  const Case('plain_card_dark', null, dark: true),
];

String _hex(Color? c) => c == null ? '-' : c.toARGB32().toRadixString(16);

List<String> _snapshot(WidgetTester tester) {
  final out = <String>[];
  void visit(Element e) {
    final w = e.widget;
    String? line;
    if (w is Material) {
      line =
          'material ${_hex(w.color)} ${w.elevation} ${w.borderRadius} ${w.shape}';
    } else if (w is RichText) {
      final s = w.text.style;
      line =
          'text ${jsonEncode(w.text.toPlainText())} ${_hex(s?.color)} '
          '${s?.fontSize} ${s?.fontWeight?.value} ${s?.letterSpacing} '
          '${w.textAlign.name} ${w.textScaler}';
    } else if (w is ColoredBox) {
      line = 'box ${_hex(w.color)}';
    } else if (w is DecoratedBox && w.decoration is BoxDecoration) {
      final d = w.decoration as BoxDecoration;
      line = 'decoration ${_hex(d.color)} ${d.border} ${d.borderRadius}';
    } else if (w is DecoratedBox) {
      line = 'decoration ${w.decoration.runtimeType}';
    } else if (w is ButtonStyleButton || w is IconButton || w is Image) {
      line = '${w.runtimeType}';
    } else if (w is ClipRRect) {
      line = 'clip ${w.borderRadius}';
    }
    final r = e.renderObject;
    if (line != null && r is RenderBox && r.hasSize) {
      final o = r.localToGlobal(Offset.zero);
      final at = [
        o.dx,
        o.dy,
        r.size.width,
        r.size.height,
      ].map((v) => v.toStringAsFixed(1)).join(',');
      out.add('$at $line');
    }
    e.visitChildren(visit);
  }

  tester.element(find.byType(EngageInApp)).visitChildren(visit);
  return out;
}

void main() {
  final file = File('test/legacy_look.json');
  final saved = !_record && file.existsSync()
      ? jsonDecode(file.readAsStringSync()) as Map<String, dynamic>
      : <String, dynamic>{};
  final seen = <String, List<String>>{};

  tearDownAll(() {
    if (_record) {
      file.writeAsStringSync(
        '${const JsonEncoder.withIndent(' ').convert(seen)}\n',
      );
    }
  });

  for (final c in _cases) {
    testWidgets('drawn as before: ${c.name}', (tester) async {
      tester.view.physicalSize = c.size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      late FtEngage engage;
      await tester.runAsync(() async {
        engage = await FtEngage.init(
          publicKey: 'pk_test_abcdefghijklmnopqrstuvwxyz012345',
          endpoint: Uri.parse('https://api.example.com'),
          transport: Feed({
            'id': 'd1',
            'trigger': {'event': 'cart.opened'},
            'layout': 'modal',
            'title': 'Plain title',
            'body': 'Plain body',
            'buttonLabel': 'Open',
            'maxShows': 1,
            'minHoursBetween': 0,
            'design': ?c.design,
          }),
          storage: MemoryStore(),
          observeLifecycle: false,
          flushInterval: null,
          platformOverride: 'android',
          sessionTimeout: null,
        );
        await engage.inApp?.refresh(force: true);
      });
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          themeMode: c.dark ? ThemeMode.dark : ThemeMode.light,
          theme: ThemeData.light(),
          darkTheme: ThemeData.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(c.scale)),
            child: Directionality(
              textDirection: c.rtl ? TextDirection.rtl : TextDirection.ltr,
              child: EngageInApp(engage: engage, style: c.style, child: child!),
            ),
          ),
          home: const Scaffold(body: Text('Shop')),
        ),
      );
      await tester.runAsync(() async {
        await engage.track('cart.opened');
        await Future<void>.delayed(const Duration(milliseconds: 10));
      });
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ft-in-app-d1')), findsOneWidget);
      final now = _snapshot(tester);
      seen[c.name] = now;
      if (!_record) expect(now, saved[c.name]);
      if (_pixels) {
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('legacy_pixels/${c.name}.png'),
        );
      }
      engage.dispose();
    });
  }
}
