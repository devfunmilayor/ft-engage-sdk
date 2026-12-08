import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_flutter/ft_engage_flutter.dart';

class _Api implements Transport, ReadTransport {
  final posts = <String>[];
  String status = 'bot';

  String _chat(List<Map<String, String>> extra) => jsonEncode({
    'conversation': {'id': 'c1', 'status': status},
    'messages': [
      {
        'id': 'm1',
        'author': 'bot',
        'body': 'Hi! How can we help?',
        'at': '2026-12-08T10:00:00Z',
      },
      ...extra,
    ],
  });

  @override
  Future<TransportResponse> get(Uri url, Map<String, String> headers) async =>
      TransportResponse(200, _chat([]));

  @override
  Future<TransportResponse> post(
    Uri url,
    Map<String, String> headers,
    String body,
  ) async {
    posts.add(url.path);
    if (url.path == '/v1/support/chat/handoff') {
      status = 'queued';
      return const TransportResponse(200, '{}');
    }
    if (url.path == '/v1/support/chat') {
      return TransportResponse(
        200,
        _chat([
          {
            'id': 'm2',
            'author': 'customer',
            'body': jsonDecode(body)['body'] as String,
            'at': '2026-12-08T10:01:00Z',
          },
        ]),
      );
    }
    return const TransportResponse(200, '{}');
  }
}

void main() {
  testWidgets('the customer chats with the AI agent, then asks for a person', (
    tester,
  ) async {
    final api = _Api();
    final client = await EngageClient.create(
      config: EngageConfig(
        publicKey: 'pk_test_abcdefghijklmnopqrstuv',
        endpoint: Uri.parse('https://api.example.com'),
        flushInterval: null,
      ),
      transport: api,
      storage: MemoryStore(),
    );
    await tester.pumpWidget(
      MaterialApp(home: EngageSupportChat(client: client)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Hi! How can we help?'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('engage-chat-input')),
      'My card was declined',
    );
    await tester.tap(find.byKey(const Key('engage-chat-send')));
    await tester.pumpAndSettle();
    expect(find.text('My card was declined'), findsOneWidget);
    await tester.tap(find.byKey(const Key('engage-talk-to-person')));
    await tester.pumpAndSettle();
    expect(find.text('Waiting for a person from the team.'), findsOneWidget);
    expect(api.posts, contains('/v1/support/chat/handoff'));
  });
}
