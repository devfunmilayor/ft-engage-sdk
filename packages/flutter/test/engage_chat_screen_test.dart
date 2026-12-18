import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_flutter/ft_engage_flutter.dart';

Map<String, String> _mode(String header, String onHeader) => {
  'background': '#F5F6F8',
  'header': header,
  'onHeader': onHeader,
  'accent': header,
  'onAccent': onHeader,
  'mine': '#F8E4EC',
  'onMine': '#0A0B0E',
  'theirs': '#FFFFFF',
  'onTheirs': '#0A0B0E',
  'muted': '#5A606B',
  'tick': '#A1265A',
  'link': '#A1265A',
};

class _Server implements ChatHttp {
  final messages = <Map<String, Object?>>[];
  Map<String, Object?>? colors;
  final sessions = <Map<String, dynamic>>[];
  Map<String, Object?>? conversation;
  final screen = <String>[];
  Map<String, Object?>? conduct;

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
        sessions.add(b);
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
              'colors': ?colors,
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
            'conduct': ?conduct,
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

Future<FtEngageChat> _start(WidgetTester tester, _Server server) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  late FtEngageChat chat;
  await tester.runAsync(() async {
    chat = await FtEngageChat.start(
      chatKey: 'ck_test_x',
      endpoint: 'https://api.test',
      http: server,
    );
    await Future<void>.delayed(const Duration(milliseconds: 30));
  });
  return chat;
}

Color _appBar(WidgetTester tester) =>
    tester.widget<AppBar>(find.byType(AppBar)).backgroundColor!;

void main() {
  testWidgets(
    'the server palette paints the header in light and dark; the AI shows with its badge, then the rep by name',
    (tester) async {
      final server = _Server()
        ..colors = {
          'light': _mode('#C02E6B', '#FFFFFF'),
          'dark': _mode('#5A1532', '#FFFFFF'),
        }
        ..conversation = {
          'id': 'c1',
          'state': 'bot',
          'lastSeq': 0,
          'customerReadSeq': 0,
          'agentReadSeq': 0,
          'customerDeliveredSeq': 0,
        };
      final chat = await _start(tester, server);
      await tester.pumpWidget(MaterialApp(home: EngageChatScreen(chat: chat)));
      await tester.pump();
      expect(_appBar(tester), const Color(0xFFC02E6B));
      expect(find.byKey(const Key('chat-ai-badge')), findsOneWidget);
      expect(find.text('AI assistant'), findsOneWidget);

      chat.debugLiveEvent({
        'type': 'typing',
        'side': 'agent',
        'name': null,
        'on': true,
      });
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('AI assistant is typing…'), findsOneWidget);

      chat.debugLiveEvent({
        'type': 'conversation',
        'conversation': {
          ...server.conversation!,
          'state': 'agent',
          'agentName': 'Tunde',
        },
      });
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Tunde'), findsOneWidget);
      expect(find.text('Online'), findsOneWidget);
      expect(find.byKey(const Key('chat-ai-badge')), findsNothing);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: Brightness.dark),
          home: EngageChatScreen(chat: chat),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(_appBar(tester), const Color(0xFF5A1532), reason: 'dark mode');
      await tester.runAsync(() => chat.dispose());
    },
  );

  testWidgets(
    'the chat notifications switch is in the menu, and turning it off tells the server',
    (tester) async {
      final server = _Server();
      final chat = await _start(tester, server);
      await tester.pumpWidget(MaterialApp(home: EngageChatScreen(chat: chat)));
      await tester.pump();
      expect(server.sessions.last['notify'], isTrue);
      await tester.tap(find.byKey(const Key('chat-menu')));
      await tester.pumpAndSettle();
      expect(find.text('Chat notifications'), findsOneWidget);
      await tester.tap(find.byKey(const Key('chat-notifications')));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pumpAndSettle();
      expect(chat.snapshot.notify, isFalse);
      expect(server.sessions.last['notify'], isFalse);
      await tester.runAsync(() => chat.dispose());
    },
  );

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
      expect(find.text('Ada'), findsOneWidget, reason: 'the rep is the header');
      expect(find.text('Online'), findsOneWidget);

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

  testWidgets(
    'an app that never wrapped itself still gets the screen share ask inside the chat',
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
      await tester.pumpWidget(MaterialApp(home: EngageChatScreen(chat: chat)));
      chat.debugLiveEvent({'type': 'screen', 'action': 'ask', 'data': 'Ada'});
      await tester.pumpAndSettle();
      expect(find.text("Ada wants to see this app's screen"), findsOneWidget);
      await tester.tap(find.text('Share'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      expect(server.screen.first, 'accept');
      expect(chat.snapshot.screen, 'on');
      await tester.tap(find.text('Stop'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      expect(server.screen.last, 'stop');
      await tester.runAsync(() async => chat.dispose());
    },
  );

  testWidgets(
    'foul language brings a warning notice, and the strict warning stays until it is closed',
    (tester) async {
      final server = _Server()
        ..conduct = {
          'level': 'warning',
          'strikes': 1,
          'text': 'Please do not use offensive words. Warning 1 of 2.',
        };
      final chat = await _start(tester, server);
      await tester.pumpWidget(MaterialApp(home: EngageChatScreen(chat: chat)));
      await tester.pump(const Duration(milliseconds: 100));
      chat.send('this is rubbish');
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('chat-conduct-warning')), findsOneWidget);
      expect(find.textContaining('Warning 1 of 2'), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        find.byKey(const Key('chat-conduct-warning')),
        findsNothing,
        reason: 'a first warning goes by itself',
      );

      server.conduct = {
        'level': 'strict',
        'strikes': 3,
        'text': 'This is a strict warning and it is on your record.',
      };
      chat.send('again');
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('chat-conduct-strict')), findsOneWidget);
      await tester.pump(const Duration(seconds: 30));
      expect(
        find.byKey(const Key('chat-conduct-strict')),
        findsOneWidget,
        reason: 'the strict warning stays until closed',
      );
      await tester.tap(find.byTooltip('Close'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('chat-conduct-strict')), findsNothing);
      await tester.runAsync(() async => chat.dispose());
    },
  );

  testWidgets(
    'the Call button shows only when the app turns it on, and opens the call screen it gave',
    (tester) async {
      final server = _Server()
        ..conversation = {
          'id': 'c1',
          'state': 'agent',
          'agentName': 'Ada',
          'lastSeq': 0,
          'customerReadSeq': 0,
          'agentReadSeq': 0,
          'customerDeliveredSeq': 0,
        };
      final chat = await _start(tester, server);
      await tester.pumpWidget(MaterialApp(home: EngageChatScreen(chat: chat)));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('chat-call')), findsNothing);

      var opened = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: EngageChatScreen(
            key: UniqueKey(),
            chat: chat,
            onCall: (context) async => opened += 1,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('chat-call')), findsOneWidget);
      expect(find.byTooltip('Call support (recorded)'), findsOneWidget);
      await tester.tap(find.byKey(const Key('chat-call')));
      expect(opened, 1);
    },
  );

  testWidgets(
    'finished chats are listed under Previous chats, and one opens to read without a way to reply',
    (tester) async {
      final server = _Server()
        ..conversation = {
          'id': 'old1',
          'state': 'ended',
          'endedBy': 'customer',
          'lastSeq': 1,
          'customerReadSeq': 1,
          'agentReadSeq': 1,
          'customerDeliveredSeq': 1,
        }
        ..messages.add({
          'id': 'm1',
          'seq': 1,
          'kind': 'text',
          'author': 'customer',
          'body': 'My transfer to GTBank failed',
          'at': '2026-12-10T09:30:00.000Z',
        });
      final chat = await _start(tester, server);
      await tester.pumpWidget(MaterialApp(home: EngageChatScreen(chat: chat)));
      await tester.pump(const Duration(milliseconds: 100));
      expect(chat.snapshot.earlier.single.id, 'old1');

      await tester.tap(find.byKey(const Key('chat-menu')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chat-previous')), findsOneWidget);
      await tester.tap(find.byKey(const Key('chat-previous')));
      await tester.pumpAndSettle();
      expect(find.text('Previous chats'), findsOneWidget);
      expect(find.byKey(const Key('previous-old1')), findsOneWidget);
      expect(find.text('My transfer to GTBank failed'), findsOneWidget);

      await tester.tap(find.byKey(const Key('previous-old1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('previous-chat-messages')), findsOneWidget);
      expect(find.text('My transfer to GTBank failed'), findsOneWidget);
      expect(
        find.byType(TextField),
        findsNothing,
        reason: 'an old chat is only read',
      );
    },
  );

  testWidgets('with no finished chats the menu has no Previous chats entry', (
    tester,
  ) async {
    final chat = await _start(tester, _Server());
    await tester.pumpWidget(MaterialApp(home: EngageChatScreen(chat: chat)));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const Key('chat-menu')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chat-previous')), findsNothing);
  });

  testWidgets(
    'the attach, message and send buttons sit inside one rounded input, on one line, and stay inside as the message grows',
    (tester) async {
      final server = _Server();
      final chat = await _start(tester, server);
      await tester.pumpWidget(MaterialApp(home: EngageChatScreen(chat: chat)));
      await tester.pump();
      final pill = tester.getRect(find.byKey(const Key('chat-composer')));
      final attach = tester.getRect(find.byTooltip('Send a photo or document'));
      final field = tester.getRect(find.byType(TextField));
      final mic = tester.getRect(find.byTooltip('Record a voice note'));
      for (final r in [attach, field, mic]) {
        expect(pill.contains(r.topLeft), isTrue, reason: '$r in $pill');
        expect(pill.contains(r.bottomRight), isTrue, reason: '$r in $pill');
      }
      expect((attach.center.dy - field.center.dy).abs(), lessThan(1));
      expect((mic.center.dy - field.center.dy).abs(), lessThan(2));
      expect(attach.right, lessThanOrEqualTo(field.left + 1));
      expect(mic.left, greaterThanOrEqualTo(field.right - 1));

      await tester.enterText(find.byType(TextField), 'one\ntwo\nthree\nfour');
      await tester.pumpAndSettle();
      final grown = tester.getRect(find.byKey(const Key('chat-composer')));
      final send = tester.getRect(find.byTooltip('Send'));
      final attach2 = tester.getRect(
        find.byTooltip('Send a photo or document'),
      );
      expect(grown.height, greaterThan(pill.height));
      expect(grown.contains(send.bottomRight), isTrue);
      expect(grown.contains(attach2.bottomRight), isTrue);
      expect(
        (grown.bottom - send.bottom),
        lessThan(10),
        reason: 'the send button stays at the bottom of the input',
      );
      await tester.runAsync(() => chat.dispose());
    },
  );
}
