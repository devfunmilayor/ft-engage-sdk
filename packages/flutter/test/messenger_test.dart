import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_flutter/ft_engage_flutter.dart';
import 'package:ft_engage_flutter/src/insights/engage_insights.dart';

Map<String, dynamic> _fixture(String name) =>
    jsonDecode(
          File('../contracts/fixtures/valid/$name.json').readAsStringSync(),
        )
        as Map<String, dynamic>;

class _Server implements ChatHttp {
  _Server() {
    final session = _fixture('chatsession-messenger')
      ..['expiresAt'] = DateTime.now()
          .add(const Duration(hours: 1))
          .toIso8601String();
    replies = {
      'POST /v1/chat/session': session,
      'GET /v1/chat/state': _fixture('chatstate-quiet')
        ..['features']['walkthrough']['done'] = true,
      'GET /v1/chat/history': _fixture('chathistory-page'),
      'GET /v1/chat/calls': _fixture('chatcalls-page'),
      'GET /v1/chat/inbox': _fixture('chatinbox-page'),
      'GET /v1/chat/messages': {
        'conversation': (session['conversations'] as List).first,
        'messages': [_fixture('chatmessage-calldeclined')],
        'more': false,
      },
    };
  }

  late final Map<String, Map<String, dynamic>> replies;
  final requests = <String>[];
  final refused = <String, (int, String)>{};

  @override
  Future<(int, String)> send(
    String method,
    Uri url,
    Map<String, String> headers, [
    String? body,
  ]) async {
    requests.add('$method ${url.path}');
    final no = refused['$method ${url.path}'];
    if (no != null) return (no.$1, jsonEncode({'error': no.$2}));
    return (200, jsonEncode(replies['$method ${url.path}'] ?? {}));
  }

  @override
  Future<int> put(
    Uri url,
    Map<String, String> headers,
    Uint8List bytes,
  ) async => 200;
}

Future<void> _pump(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
}

Future<void> _open(
  WidgetTester tester,
  _Server server, {
  Size size = const Size(390, 844),
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final chat = await FtEngageChat.start(
    chatKey: 'ck_test_key',
    endpoint: 'https://api.example.com',
    http: server,
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: brightness),
      home: EngageMessenger(chat: chat),
    ),
  );
  await _pump(tester);
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await chat.dispose();
    await tester.pump(const Duration(seconds: 5));
  });
}

List<String> _words() {
  final digest = readScreen();
  return [...digest.texts, ...digest.buttons, ?digest.title];
}

String? _tapped(WidgetTester tester, Finder finder) {
  final result = HitTestResult();
  WidgetsBinding.instance.hitTestInView(
    result,
    tester.getCenter(finder),
    tester.view.viewId,
  );
  return readTap(result).label;
}

void main() {
  testWidgets('a refused chat list says why and can be tried again', (
    tester,
  ) async {
    final server = _Server();
    server.refused['GET /v1/chat/history'] = (403, 'identity_required');
    await _open(tester, server);
    expect(find.text('Chats could not be opened'), findsOneWidget);
    expect(find.textContaining('confirm your account'), findsOneWidget);

    server.refused.clear();
    await tester.tap(find.text('Try again'));
    await _pump(tester);
    expect(find.text('Chats could not be opened'), findsNothing);
    expect(find.byTooltip('New chat'), findsOneWidget);
  });

  testWidgets('a list that did not load is not shown as no chats', (
    tester,
  ) async {
    final server = _Server();
    server.refused['GET /v1/chat/history'] = (500, 'server_error');
    await _open(tester, server);
    expect(find.text('No chats yet'), findsNothing);
    expect(find.text('Chats could not be loaded'), findsOneWidget);

    server.refused.clear();
    await tester.tap(find.text('Try again'));
    await _pump(tester);
    expect(find.text('Chats could not be loaded'), findsNothing);
  });

  testWidgets('tickets open from the chat list with their timeline', (
    tester,
  ) async {
    final server = _Server();
    server.replies['GET /v1/chat/state']!['features']['tickets'] = true;
    server.replies['GET /v1/chat/tickets'] = _fixture('chattickets-page');
    server.replies['GET /v1/chat/tickets/tkt_1'] = _fixture(
      'chatticketitem-timeline',
    );
    await _open(tester, server);
    await tester.tap(find.text('Your tickets'));
    await _pump(tester);
    expect(_words(), isEmpty);
    await tester.tap(find.textContaining('Transfer not received').last);
    await _pump(tester);
    expect(find.text('Ticket #12'), findsOneWidget);
    expect(find.text('Open the chat'), findsOneWidget);
    expect(_words(), isEmpty);
  });

  testWidgets('a customer reacts from the message menu and takes it off', (
    tester,
  ) async {
    final server = _Server();
    server.replies['GET /v1/chat/state']!['features']['reactions'] = true;
    Map<String, Object> line([List<Object> reactions = const []]) => {
      'id': 'm1',
      'seq': 1,
      'kind': 'text',
      'author': 'agent',
      'body': 'Your transfer is back.',
      'at': DateTime.now().toIso8601String(),
      'reactions': reactions,
    };
    server.replies['GET /v1/chat/messages']!['messages'] = [line()];
    server.replies['PUT /v1/chat/messages/m1/reaction'] = {
      'message': line([
        {'emoji': '👍', 'by': 'customer'},
      ]),
    };
    server.replies['DELETE /v1/chat/messages/m1/reaction'] = {
      'message': line(),
    };
    await _open(tester, server);
    await tester.tap(find.text('Transfer not received'));
    await _pump(tester);
    await tester.longPress(find.textContaining('Your transfer is back.'));
    await _pump(tester);
    await tester.tap(find.byTooltip('React 👍'));
    await _pump(tester);
    expect(server.requests, contains('PUT /v1/chat/messages/m1/reaction'));
    expect(_words(), isEmpty);
    await tester.tap(find.text('👍'));
    await _pump(tester);
    expect(server.requests, contains('DELETE /v1/chat/messages/m1/reaction'));
  });

  testWidgets('a tap anywhere on the messenger carries no words', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _open(tester, _Server());
    expect(_tapped(tester, find.text('Calls')), isNull);
    await tester.tap(find.text('Transfer not received'));
    await _pump(tester);
    expect(_tapped(tester, find.byTooltip('Chat details')), isNull);
    await tester.tap(find.byTooltip('Chat details'));
    await _pump(tester);
    expect(_tapped(tester, find.text('Search in this chat')), isNull);
    semantics.dispose();
  });

  testWidgets('nothing on the messenger is read as screen text', (
    tester,
  ) async {
    await _open(tester, _Server());
    expect(find.text('Transfer not received'), findsOneWidget);
    expect(_words(), isEmpty);
    await tester.tap(find.text('Transfer not received'));
    await _pump(tester);
    expect(_words(), isEmpty);
    await tester.tap(find.byTooltip('Chat details'));
    await _pump(tester);
    expect(find.text('Search in this chat'), findsOneWidget);
    expect(_words(), isEmpty);
  });

  testWidgets('chats list, tabs and unread badges', (tester) async {
    await _open(tester, _Server());
    expect(find.text('Transfer not received'), findsOneWidget);
    expect(find.text('Messages'), findsNothing);
    for (final tab in ['Chats', 'Calls', 'Updates']) {
      expect(find.text(tab), findsWidgets);
    }
    expect(find.text('Help'), findsNothing);
    expect(find.text('Ended'), findsOneWidget);
    await tester.tap(find.text('Resolved'));
    await _pump(tester);
    expect(find.text('Transfer not received'), findsNothing);
  });

  testWidgets('calls show missed, received and dialled', (tester) async {
    final server = _Server();
    await _open(tester, server);
    await tester.tap(find.text('Calls'));
    await _pump(tester);
    expect(find.text('Missed'), findsNWidgets(2));
    expect(find.text('Received, 4 min 12 s'), findsOneWidget);
    expect(find.text('Dialled, cancelled'), findsOneWidget);
    expect(find.text('Call us'), findsNothing);
    expect(server.requests, contains('POST /v1/chat/calls/seen'));
    await tester.tap(find.text('Missed').last);
    await _pump(tester);
    expect(find.text('Not answered'), findsOneWidget);
  });

  testWidgets('updates can be read and opened', (tester) async {
    final server = _Server();
    await _open(tester, server);
    await tester.tap(find.text('Updates'));
    await _pump(tester);
    expect(find.text('Your virtual card is ready'), findsOneWidget);
    await tester.tap(find.text('Mark all read'));
    await _pump(tester);
    expect(server.requests, contains('POST /v1/chat/inbox/read'));
    expect(find.text('Mark all read'), findsNothing);
    await tester.tap(find.text('Your virtual card is ready'));
    await _pump(tester);
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('composer sends only once there is something', (tester) async {
    final server = _Server();
    await _open(tester, server);
    await tester.tap(find.text('Transfer not received'));
    await _pump(tester);
    IconButton send() => tester.widget<IconButton>(
      find.ancestor(
        of: find.byIcon(Icons.send_outlined),
        matching: find.byType(IconButton),
      ),
    );
    expect(find.text('Call not answered'), findsNothing);
    expect(find.text('Call declined'), findsOneWidget);
    expect(send().onPressed, isNull);
    await tester.tap(find.byTooltip('Emoji'));
    await _pump(tester);
    await tester.tap(find.text('👍'));
    await tester.pump();
    expect(send().onPressed, isNotNull);
    await tester.tap(find.byTooltip('Send'));
    await _pump(tester);
    expect(server.requests, contains('POST /v1/chat/messages'));
    await tester.tap(find.byTooltip('Attach'));
    await _pump(tester);
    expect(find.text('Document'), findsOneWidget);
    expect(find.text('Share screen'), findsOneWidget);
  });

  testWidgets('a pinned chat goes under its own heading and stays there', (
    tester,
  ) async {
    final server = _Server();
    await _open(tester, server);
    expect(find.text('Pinned'), findsNothing);
    await tester.tap(find.text('Transfer not received'));
    await _pump(tester);
    await tester.tap(find.byTooltip('Chat details'));
    await _pump(tester);
    await tester.tap(find.text('Pin chat'));
    await _pump(tester);
    await tester.tap(find.byTooltip('Back'));
    await _pump(tester);
    expect(find.text('Pinned'), findsOneWidget);
    expect(_words(), isEmpty);
  });

  testWidgets('search in a chat says how many matched and marks the words', (
    tester,
  ) async {
    final server = _Server();
    await _open(tester, server);
    await tester.tap(find.text('Transfer not received'));
    await _pump(tester);
    await tester.tap(find.byTooltip('Chat details'));
    await _pump(tester);
    await tester.tap(find.text('Search in this chat'));
    await _pump(tester);
    await tester.enterText(
      find.widgetWithText(TextField, 'Search in this chat'),
      'nothing like this',
    );
    await _pump(tester);
    expect(find.text('No message has that word.'), findsOneWidget);
    expect(find.text('0 matches'), findsOneWidget);
    expect(_words(), isEmpty);
  });

  testWidgets('a paused plan keeps updates working', (tester) async {
    final server = _Server();
    server.replies['GET /v1/chat/state']!['state'] = 'paused';
    await _open(tester, server);
    expect(find.text('Marula chat is paused'), findsOneWidget);
    await tester.tap(find.text('Updates'));
    await _pump(tester);
    expect(find.text('Your virtual card is ready'), findsOneWidget);
  });

  testWidgets('parts switched off are not shown', (tester) async {
    final server = _Server();
    final features =
        server.replies['GET /v1/chat/state']!['features']
            as Map<String, dynamic>;
    features.addAll({
      'calls': false,
      'customerCalls': false,
      'inbox': false,
      'attachments': false,
      'voiceNotes': false,
      'screenShare': false,
    });
    await _open(tester, server);
    expect(find.text('Calls'), findsNothing);
    expect(find.text('Updates'), findsNothing);
    await tester.tap(find.text('Transfer not received'));
    await _pump(tester);
    expect(find.byTooltip('Send'), findsOneWidget);
    expect(find.byTooltip('Attach'), findsNothing);
    expect(find.byTooltip('Record a voice note'), findsNothing);
  });

  testWidgets('chat switched off says so and keeps updates', (tester) async {
    final server = _Server();
    (server.replies['GET /v1/chat/state']!['features'] as Map<String, dynamic>)
        .addAll({
          'chats': false,
          'calls': false,
          'history': false,
          'tabs': {
            'order': ['chats', 'updates'],
            'first': 'updates',
          },
        });
    await _open(tester, server);
    expect(find.text('Your virtual card is ready'), findsOneWidget);
    expect(find.text('Chats'), findsNothing);
  });

  testWidgets('tablet in dark uses a rail with list and detail', (
    tester,
  ) async {
    await _open(
      tester,
      _Server(),
      size: const Size(1100, 800),
      brightness: Brightness.dark,
    );
    expect(find.text('Nothing selected'), findsOneWidget);
    await tester.tap(find.text('Transfer not received'));
    await _pump(tester);
    expect(find.byTooltip('Chat details'), findsOneWidget);
    expect(find.text('Transfer not received'), findsOneWidget);
  });

  testWidgets('walkthrough shows once, can be paused and skipped', (
    tester,
  ) async {
    final server = _Server();
    server.replies['GET /v1/chat/state']!['features']['walkthrough']['done'] =
        false;
    await _open(tester, server);
    expect(find.text('Welcome to Marula support'), findsOneWidget);
    await tester.tap(find.text('Show me'));
    await _pump(tester);
    expect(find.text('Every chat is kept'), findsOneWidget);
    await tester.tap(find.byTooltip('Pause'));
    await tester.pump(const Duration(seconds: 12));
    expect(find.text('Every chat is kept'), findsOneWidget);
    await tester.tap(find.text('Skip'));
    await _pump(tester);
    expect(find.text('Every chat is kept'), findsNothing);
    expect(server.requests, contains('PUT /v1/chat/tour'));
  });

  testWidgets('the team screen highlight and red stop bar', (tester) async {
    final server = _Server();
    final chat = await FtEngageChat.start(
      chatKey: 'ck_test_key',
      endpoint: 'https://api.example.com',
      http: server,
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) =>
            EngageScreenShare(chat: chat, child: child!),
        home: const Scaffold(),
      ),
    );
    await _pump(tester);
    chat.debugLiveEvent(_fixture('chatevent-screen-on'));
    chat.debugLiveEvent(_fixture('chatevent-screen-highlight'));
    await _pump(tester);
    expect(find.byKey(const Key('share-highlight')), findsOneWidget);
    expect(find.text('Stop'), findsOneWidget);
    await tester.tap(find.text('Stop'));
    await _pump(tester);
    expect(find.byKey(const Key('share-highlight')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await chat.dispose();
    await tester.pump(const Duration(seconds: 25));
  });
}
