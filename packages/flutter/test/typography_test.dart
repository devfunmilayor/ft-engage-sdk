import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:ft_engage_flutter/src/in_app/design_blocks.dart';
import 'package:ft_engage_flutter/src/in_app/font_style.dart';

void main() {
  test('a font object is read, and bad parts are dropped', () {
    final font = InAppFont.parse({
      'family': 'Inter',
      'weight': 600,
      'size': 22,
      'lineHeight': 1.3,
      'letterSpacing': -0.5,
    })!;
    expect((font.family, font.weight, font.size), ('Inter', 600, 22));
    expect(InAppFont.parse({'size': 200, 'family': 'a;b'}), isNull);
    expect(InAppFont.parse(null), isNull);
    final inbox = Inbox.fromJson({
      'messages': [
        {
          'id': '1',
          'title': 'T',
          'style': {
            'title': {'weight': 800},
          },
        },
      ],
    });
    expect(inbox.messages.single.titleFont?.weight, 800);
    expect(inbox.messages.single.copyWith(read: true).titleFont, isNotNull);
  });

  test('nothing asked leaves the app style as it was', () {
    const base = TextStyle(fontFamily: 'App', fontSize: 14);
    expect(withBlockFont(base, null), same(base));
    final sized = withBlockFont(base, const InAppFont(size: 20))!;
    expect((sized.fontFamily, sized.fontSize), ('App', 20));
  });

  testWidgets('a block is drawn with its type and grows with text size', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: Builder(
              builder: (context) => DesignBlocks(
                blocks: const [
                  HeadingBlock(
                    'Hello',
                    font: InAppFont(family: 'mono', weight: 300, size: 20),
                  ),
                ],
                theme: DesignTheme(
                  text: Colors.black,
                  muted: Colors.grey,
                  accent: Colors.teal,
                  onAccent: Colors.white,
                  radius: 12,
                  textTheme: Theme.of(context).textTheme,
                ),
                run: (_) async {},
                onRate: (_, _) {},
              ),
            ),
          ),
        ),
      ),
    );
    final text = tester.widget<Text>(find.text('Hello'));
    expect(text.style?.fontSize, 20);
    expect(text.style?.fontWeight, FontWeight.w300);
    expect(text.style?.fontFamily, 'monospace');
    expect(tester.getSize(find.text('Hello')).height, greaterThan(40));
  });
}
