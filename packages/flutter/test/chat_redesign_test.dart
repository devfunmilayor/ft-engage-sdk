import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:ft_engage_flutter/ft_engage_flutter.dart';
import 'package:ft_engage_flutter/src/chat/chat_bits.dart';
import 'package:ft_engage_flutter/src/chat/chat_document.dart';
import 'package:ft_engage_flutter/src/chat/chat_speed.dart';
import 'package:ft_engage_flutter/src/chat/chat_style.dart';
import 'package:ft_engage_flutter/src/chat/previous_chats.dart';

class _Server implements ChatHttp {
  final earlier = <Map<String, Object?>>[];

  @override
  Future<(int, String)> send(
    String method,
    Uri url,
    Map<String, String> headers, [
    String? body,
  ]) async {
    if (url.path == '/v1/chat/session') {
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
          'conversations': earlier,
        }),
      );
    }
    if (url.path == '/v1/chat/media') {
      return (200, jsonEncode({'url': 'https://files.test/report.pdf?sig=1'}));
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

Future<FtEngageChat> _chat(WidgetTester tester, _Server server) async {
  late FtEngageChat chat;
  await tester.runAsync(() async {
    chat = await FtEngageChat.start(
      chatKey: 'ck_test_x',
      endpoint: 'https://api.test',
      http: server,
    );
  });
  return chat;
}

void main() {
  test('the speed steps through 1x, 1.25x, 1.5x and 2x and back', () {
    var s = 1.0;
    final seen = <String>[chatSpeedLabel(s)];
    for (var i = 0; i < 4; i++) {
      s = nextChatSpeed(s);
      seen.add(chatSpeedLabel(s));
    }
    expect(seen, ['1×', '1.25×', '1.5×', '2×', '1×']);
  });

  testWidgets('tapping the speed pill asks for the next speed', (tester) async {
    double? asked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SpeedPill(
            speed: 1.5,
            color: Colors.black,
            onChanged: (v) => asked = v,
          ),
        ),
      ),
    );
    expect(find.text('1.5×'), findsOneWidget);
    await tester.tap(find.byType(SpeedPill));
    expect(asked, 2.0);
  });

  testWidgets('a document in the chat opens when it is tapped', (tester) async {
    final chat = await _chat(tester, _Server());
    final opened = <Uri>[];
    final before = openDocumentUrl;
    openDocumentUrl = (url) async {
      opened.add(url);
      return true;
    };
    addTearDown(() => openDocumentUrl = before);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChatDocumentTile(
            attachment: const ChatAttachment(
              key: 'chat/p/c/report.pdf',
              mime: 'application/pdf',
              name: 'Statement.pdf',
            ),
            chat: chat,
            colors: const ChatColors(accent: Color(0xFF0E7C66), dark: false),
            mine: false,
          ),
        ),
      ),
    );
    expect(find.text('Statement.pdf'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('chat-document')));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();
    expect(opened.single.toString(), 'https://files.test/report.pdf?sig=1');
    await tester.runAsync(() async => chat.dispose());
  });

  testWidgets(
    'a document that cannot be opened says so and can be tried again',
    (tester) async {
      final chat = await _chat(tester, _Server());
      final before = openDocumentUrl;
      openDocumentUrl = (url) async => false;
      addTearDown(() => openDocumentUrl = before);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChatDocumentTile(
              attachment: const ChatAttachment(
                key: 'k',
                mime: 'application/pdf',
                name: 'Statement.pdf',
              ),
              chat: chat,
              colors: const ChatColors(accent: Color(0xFF0E7C66), dark: false),
              mine: true,
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const Key('chat-document')));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(find.textContaining('Could not open'), findsOneWidget);
      await tester.runAsync(() async => chat.dispose());
    },
  );

  testWidgets(
    'the chat uses the bundled company font unless the app gives its own',
    (tester) async {
      String? family;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => withChatFont(
              context,
              Builder(
                builder: (inner) {
                  family = DefaultTextStyle.of(inner).style.fontFamily;
                  return const SizedBox();
                },
              ),
            ),
          ),
        ),
      );
      expect(family, 'packages/ft_engage_flutter/Outfit');
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => withChatFont(
              context,
              Builder(
                builder: (inner) {
                  family = DefaultTextStyle.of(inner).style.fontFamily;
                  return const SizedBox();
                },
              ),
              family: 'Inter',
            ),
          ),
        ),
      );
      expect(family, 'Inter');
    },
  );

  testWidgets(
    'every finished chat is listed on a full screen, not only the first twenty',
    (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final server = _Server();
      for (var i = 0; i < 25; i++) {
        server.earlier.add({
          'id': 'old$i',
          'state': 'ended',
          'endedBy': 'customer',
          'lastSeq': 0,
          'customerReadSeq': 0,
          'agentReadSeq': 0,
          'customerDeliveredSeq': 0,
        });
      }
      final chat = await _chat(tester, server);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showPreviousChats(
                context,
                chat,
                const ChatColors(accent: Color(0xFF0E7C66), dark: false),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('previous-chats-screen')), findsOneWidget);
      expect(find.text('25 conversations'), findsOneWidget);
      await tester.dragUntilVisible(
        find.byKey(const Key('previous-old24')),
        find.byKey(const Key('previous-chats-list')),
        const Offset(0, -300),
      );
      expect(find.byKey(const Key('previous-old24')), findsOneWidget);
      await tester.runAsync(() async => chat.dispose());
    },
  );
}
