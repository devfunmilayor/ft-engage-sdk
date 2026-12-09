import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_flutter/ft_engage_flutter.dart';

class _Server implements ChatHttp {
  final messages = <Map<String, Object?>>[];
  Map<String, Object?>? conversation;
  final screen = <String>[];

  @override
  Future<(int, String)> send(
    String method,
    Uri url,
    Map<String, String> headers, [
    String? body,
  ]) async {
    final b = body == null
        ? <String, dynamic>{}
        : jsonDecode(body) as Map<String, dynamic>;
    switch (url.path) {
      case '/v1/chat/session':
        return (
          200,
          jsonEncode({
            'token': 'cs1.t',
            'expiresAt': DateTime.now()
                .add(const Duration(hours: 1))
                .toIso8601String(),
            'state': 'trial',
            'theme': {
              'teamName': 'Acme Support',
              'accent': '#0E7C66',
              'greeting': 'Hi! How can we help?',
            },
            'options': {},
            'conversations': [if (conversation != null) conversation],
          }),
        );
      case '/v1/chat/messages' when method == 'POST':
        conversation ??= {
          'id': 'c1',
          'state': 'agent',
          'agentName': 'Ada',
          'lastSeq': 0,
          'customerReadSeq': 0,
          'agentReadSeq': 0,
          'customerDeliveredSeq': 0,
        };
        final seq = (conversation!['lastSeq'] as int) + 1;
        conversation!['lastSeq'] = seq;
        final m = {
          'id': 'm$seq',
          'seq': seq,
          'kind': 'text',
          'author': 'customer',
          'body': b['body'],
          'clientId': b['clientId'],
          'at': DateTime.now().toIso8601String(),
        };
        messages.add(m);
        return (
          200,
          jsonEncode({
            'conversation': conversation,
            'messages': [m],
          }),
        );
      case '/v1/chat/messages':
        return (
          200,
          jsonEncode({'conversation': conversation, 'messages': messages}),
        );
      case '/v1/chat/end':
        conversation = {
          ...?conversation,
          'state': 'ended',
          'endedBy': 'customer',
        };
        return (200, jsonEncode({'conversation': conversation}));
      case '/v1/chat/screen' || '/v1/chat/screen/frame':
        screen.add(
          b['action'] as String? ??
              'frame:${(b['frame'] as String).substring(0, 15)}',
        );
        return (200, '{}');
      case '/v1/chat/rating':
        conversation = {...?conversation, 'rating': b['rating']};
        return (200, jsonEncode({'conversation': conversation}));
    }
    return (200, '{}');
  }

  @override
  Future<int> put(
    Uri url,
    Map<String, String> headers,
    Uint8List bytes,
  ) async => 200;
}

void main() {
  testWidgets(
    'the customer chats, ends the chat, it locks, and the rating sheet asks how it went',
    (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final server = _Server();
      late FtEngageChat chat;
      await tester.runAsync(() async {
        chat = await FtEngageChat.start(
          chatKey: 'ck_test_x',
          endpoint: 'https://api.test',
          http: server,
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
      });
      await tester.pumpWidget(MaterialApp(home: EngageChatScreen(chat: chat)));
      await tester.pump();
      expect(find.text('Acme Support'), findsOneWidget);
      expect(find.text('Hi! How can we help?'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'My transfer failed');
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      await tester.tap(find.byTooltip('Send'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('My transfer failed'), findsOneWidget);
      expect(server.messages, hasLength(1));
      expect(find.text('Ada is here'), findsOneWidget);

      await tester.runAsync(() => chat.end());
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('This chat has ended.'), findsOneWidget);
      expect(find.text('Start a new chat'), findsOneWidget);
      expect(find.byType(TextField), findsNothing, reason: 'locked');
      expect(find.text('How was this chat?'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('😍').last);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Loved it'), findsOneWidget);

      await tester.runAsync(() => chat.dispose());
    },
  );

  testWidgets(
    'screen sharing: the customer is asked, agrees, frames are sent, and the bar stops it',
    (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final server = _Server();
      late FtEngageChat chat;
      await tester.runAsync(() async {
        chat = await FtEngageChat.start(
          chatKey: 'ck_test_x',
          endpoint: 'https://api.test',
          http: server,
        );
        chat.send('The pay button does nothing');
        await Future<void>.delayed(const Duration(milliseconds: 30));
      });
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) =>
              EngageScreenShare(chat: chat, child: child!),
          home: const Scaffold(body: Center(child: Text('Checkout'))),
        ),
      );
      chat.debugLiveEvent({'type': 'screen', 'action': 'ask', 'data': 'Ada'});
      await tester.pumpAndSettle();
      expect(find.text("Ada wants to see this app's screen"), findsOneWidget);
      await tester.tap(find.text('Share'));
      for (var i = 0; i < 12; i++) {
        if (server.screen.any((s) => s.startsWith('frame'))) break;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(server.screen.first, 'accept');
      expect(
        server.screen.any((s) => s.startsWith('frame:data:image/png')),
        isTrue,
        reason: 'a masked frame was sent',
      );
      await tester.pumpAndSettle();
      expect(find.text('Sharing this app with Acme Support'), findsOneWidget);
      chat.debugLiveEvent({
        'type': 'screen',
        'action': 'point',
        'data': '0.5000,0.5000',
      });
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Stop'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      expect(server.screen.last, 'stop');
      expect(chat.snapshot.screen, isNull);
      await tester.runAsync(() async => chat.dispose());
    },
  );
}
