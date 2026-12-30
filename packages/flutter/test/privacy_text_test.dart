import 'dart:convert';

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

  testWidgets('what is said on a chat screen is not read', (tester) async {
    final client = await EngageClient.create(
      config: EngageConfig(
        publicKey: 'pk_test_abcdefghijklmnopqrstuv',
        endpoint: Uri.parse('https://api.example.com'),
        flushInterval: null,
      ),
      transport: _Chat(),
      storage: MemoryStore(),
    );
    await tester.pumpWidget(
      MaterialApp(home: EngageSupportChat(client: client)),
    );
    await tester.pumpAndSettle();
    expect(find.text('I live on Allen Avenue'), findsOneWidget);
    expect(readScreen().toProps().toString(), isNot(contains('Allen')));
  });
}

class _Chat implements Transport, ReadTransport {
  @override
  Future<TransportResponse> get(Uri url, Map<String, String> headers) async =>
      TransportResponse(
        200,
        jsonEncode({
          'conversation': {'id': 'c1', 'status': 'bot'},
          'messages': [
            {
              'id': 'm1',
              'author': 'customer',
              'body': 'I live on Allen Avenue',
              'at': '2026-12-08T10:00:00Z',
            },
          ],
        }),
      );

  @override
  Future<TransportResponse> post(
    Uri url,
    Map<String, String> headers,
    String body,
  ) async => const TransportResponse(200, '{}');
}
