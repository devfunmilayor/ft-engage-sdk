import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_flutter/ft_engage_flutter.dart';
import 'package:ft_engage_flutter/src/in_app/in_app_card.dart';

InAppMessage parsed(Map<String, Object?> extra) => InAppMessage.tryParse({
  'id': 'm1',
  'trigger': {'event': 'app.opened'},
  'layout': 'banner',
  'title': 'One tap to finish',
  'body': 'Your profile is nearly done.',
  'buttonLabel': 'Finish',
  'maxShows': 1,
  'minHoursBetween': 0,
  ...extra,
})!;

double top(WidgetTester tester, String key) =>
    tester.getTopLeft(find.byKey(Key(key))).dy;

void main() {
  test(
    'position, image and part order come from the console, with safe defaults',
    () {
      final plain = parsed({});
      expect(plain.position, InAppPosition.top);
      expect(plain.parts, [InAppPart.title, InAppPart.body, InAppPart.button]);
      expect(parsed({'layout': 'modal'}).position, InAppPosition.center);

      final full = parsed({
        'position': 'bottom',
        'imageUrl': 'https://cdn.example.com/hero.png',
        'blocks': ['button', 'image', 'title', 'body'],
      });
      expect(full.position, InAppPosition.bottom);
      expect(full.parts, [
        InAppPart.button,
        InAppPart.image,
        InAppPart.title,
        InAppPart.body,
      ]);

      final unsafe = parsed({
        'position': 'sideways',
        'imageUrl': 'http://cdn.example.com/hero.png',
        'blocks': ['image', 'body', 'confetti'],
      });
      expect(unsafe.position, InAppPosition.top);
      expect(unsafe.imageUrl, isNull);
      expect(unsafe.parts, [InAppPart.body, InAppPart.title]);
    },
  );

  testWidgets('the card draws its parts in the order the console set', (
    tester,
  ) async {
    final m = parsed({
      'blocks': ['button', 'body', 'title'],
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InAppCard(
            message: m,
            style: const InAppStyle(),
            onAction: () {},
            onClose: () {},
          ),
        ),
      ),
    );
    expect(
      top(tester, 'ft-in-app-action'),
      lessThan(top(tester, 'ft-in-app-body')),
    );
    expect(
      top(tester, 'ft-in-app-body'),
      lessThan(top(tester, 'ft-in-app-title')),
    );
    expect(find.byKey(const Key('ft-in-app-image')), findsNothing);
    expect(find.byKey(const Key('ft-in-app-close')), findsOneWidget);
  });
}
