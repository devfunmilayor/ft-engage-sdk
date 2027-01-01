import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_flutter/ft_engage_flutter.dart';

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
    final state = _fixture('chatstate-quiet');
    (state['features'] as Map<String, dynamic>)
      ..['walkthrough']['done'] = true
      ..['help'] = true
      ..['mute'] = true
      ..['mutedChats'] = <String>[]
      ..['emailCopy'] = true
      ..['topics'] = [
        {'id': 't1', 'title': 'Cards', 'hint': 'Blocked or lost'},
      ]
      ..['tabs'] = {
        'order': ['chats', 'help'],
        'first': 'chats',
      };
    replies = {
      'POST /v1/chat/session': session,
      'GET /v1/chat/state': state,
      'GET /v1/chat/help': {
        'topics': [
          {'id': 'money', 'title': 'Money', 'count': 1},
        ],
        'mostRead': [
          {'id': 'a1', 'title': 'Refunds', 'topic': 'Money', 'summary': 'Days'},
        ],
        'articles': <Object>[],
      },
      'GET /v1/chat/help/a1': {
        'id': 'a1',
        'title': 'Refunds',
        'topic': 'Money',
        'summary': 'Days',
        'steps': <String>[],
        'body': ['Refunds take five days.'],
      },
    };
  }

  late final Map<String, Map<String, dynamic>> replies;
  final requests = <String>[];
  final bodies = <String>[];

  @override
  Future<(int, String)> send(
    String method,
    Uri url,
    Map<String, String> headers, [
    String? body,
  ]) async {
    requests.add('$method ${url.path}');
    if (body != null) bodies.add(body);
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

Future<void> _open(WidgetTester tester, _Server server) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final chat = await FtEngageChat.start(
    chatKey: 'ck_test_key',
    endpoint: 'https://api.example.com',
    http: server,
  );
  await tester.pumpWidget(MaterialApp(home: EngageMessenger(chat: chat)));
  await _pump(tester);
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await chat.dispose();
    await tester.pump(const Duration(seconds: 5));
  });
}

void main() {
  testWidgets('published articles fill the Help tab with no host source', (
    tester,
  ) async {
    final server = _Server();
    await _open(tester, server);
    await tester.tap(find.text('Help').last);
    await _pump(tester);
    await tester.tap(find.text('Refunds'));
    await _pump(tester);
    expect(find.text('Refunds take five days.'), findsOneWidget);
    expect(server.requests, contains('GET /v1/chat/help/a1'));
  });

  test('server features carry topics, mute and email copy', () {
    final f = MessengerFeatures.fromJson(const {
      'topics': [
        {'id': 't1', 'title': 'Cards'},
        {'title': 'no id'},
      ],
      'mute': true,
      'mutedChats': ['c1'],
    });
    expect(f.topics.map((t) => t.title), ['Cards']);
    expect(f.mutedChats, {'c1'});
    expect(f.emailCopy, isFalse);
    expect(f.withMuted(const {}).topics, f.topics);
  });

  testWidgets('a topic places the new chat it opens', (tester) async {
    final server = _Server();
    final chat = await FtEngageChat.start(
      chatKey: 'ck_test_key',
      endpoint: 'https://api.example.com',
      http: server,
    );
    chat.openNewConversation();
    chat.send('Cards', topicId: 't1');
    await _pump(tester);
    expect(
      server.bodies.map(jsonDecode).whereType<Map<String, dynamic>>(),
      contains(containsPair('topicId', 't1')),
    );
    await chat.dispose();
    await tester.pump(const Duration(seconds: 5));
  });
}
