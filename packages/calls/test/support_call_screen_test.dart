import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_calls/ft_engage_calls.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

class _Transport implements Transport {
  final sent = <String>[];
  int status = 409;
  String error = 'needs_an_agent';

  @override
  Future<TransportResponse> post(
    Uri url,
    Map<String, String> headers,
    String body,
  ) async {
    sent.add(url.path);
    if (url.path == '/v1/support/chat/handoff') {
      return const TransportResponse(200, '{}');
    }
    if (url.path == '/v1/support/chat/call') {
      return TransportResponse(status, jsonEncode({'error': error}));
    }
    return const TransportResponse(200, '{}');
  }
}

Future<EngageClient> _client(_Transport t) => EngageClient.create(
  config: EngageConfig(
    publicKey: 'pk_test_abcdefghijklmnopqrstuvwxyz012345',
    endpoint: Uri.parse('https://api.example.com'),
    liveEndpoint: Uri.parse('wss://live.example.com/v1/graphql/ws'),
    flushInterval: null,
  ),
  transport: t,
  storage: MemoryStore(),
);

Future<void> _open(WidgetTester tester, EngageClient client) async {
  await tester.pumpWidget(
    MaterialApp(
      home: SupportCallScreen(key: UniqueKey(), client: client),
    ),
  );
}

void main() {
  testWidgets(
    'before dialling, the customer is told every call is recorded and must accept it',
    (tester) async {
      final t = _Transport();
      await _open(tester, await _client(t));
      expect(find.text('Call support'), findsOneWidget);
      expect(find.textContaining('recorded for quality'), findsOneWidget);
      expect(find.byKey(const Key('call-recorded')), findsOneWidget);
      expect(find.text('Call, I understand it is recorded'), findsOneWidget);
      expect(t.sent, isEmpty, reason: 'nothing is dialled until they agree');
    },
  );

  testWidgets(
    'with nobody on the chat they are offered a person, and asking is sent once',
    (tester) async {
      final t = _Transport();
      await _open(tester, await _client(t));
      await tester.tap(find.byKey(const Key('call-start')));
      await tester.pumpAndSettle();
      expect(find.text('Could not call'), findsOneWidget);
      expect(
        find.textContaining('No one from the team is on your chat'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('call-recorded')), findsNothing);
      await tester.tap(find.byKey(const Key('call-ask-person')));
      await tester.pumpAndSettle();
      expect(t.sent, contains('/v1/support/chat/handoff'));
      expect(find.textContaining('asked the team to join'), findsOneWidget);
      expect(find.byKey(const Key('call-ask-person')), findsNothing);
    },
  );

  testWidgets(
    'when the team cannot record, the call is refused with a plain reason',
    (tester) async {
      final t = _Transport()
        ..status = 503
        ..error = 'recording_unavailable';
      await _open(tester, await _client(t));
      await tester.tap(find.byKey(const Key('call-start')));
      await tester.pumpAndSettle();
      expect(find.textContaining('recording is not available'), findsOneWidget);
      expect(find.byKey(const Key('call-ask-person')), findsNothing);
    },
  );

  testWidgets('used-up minutes and a missing chat each say what to do', (
    tester,
  ) async {
    final t = _Transport()
      ..status = 402
      ..error = 'call_minutes_used_up';
    final client = await _client(t);
    await _open(tester, client);
    await tester.tap(find.byKey(const Key('call-start')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Send us a message'), findsOneWidget);

    t
      ..status = 404
      ..error = 'no_conversation';
    await _open(tester, client);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('call-start')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Send us a message first'), findsOneWidget);
  });
}
