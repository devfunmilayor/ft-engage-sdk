import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_flutter/ft_engage_flutter.dart';

void main() {
  testWidgets('names on a screen are masked with Edge AI off', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(title: const Text('Pay Chiamaka Okonkwo')),
          body: Column(
            children: [
              const Text('Last paid to Adeyemi Balogun'),
              ElevatedButton(
                onPressed: () {},
                child: const Text('Send to Chiamaka Okonkwo'),
              ),
            ],
          ),
        ),
      ),
    );
    final props = readScreen().toProps().toString();
    for (final name in ['Chiamaka', 'Okonkwo', 'Adeyemi', 'Balogun']) {
      expect(props, isNot(contains(name)));
    }
    expect(props, contains('Send to •••••••• •••••••'));
    expect(find.text('Pay Chiamaka Okonkwo'), findsOneWidget);
  });
}
