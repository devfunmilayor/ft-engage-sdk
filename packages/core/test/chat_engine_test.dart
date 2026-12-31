import 'dart:convert';
import 'dart:typed_data';

import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

class FakeChatServer implements ChatHttp {
  FakeChatServer({this.paused = false});

  bool offline = false;
  final bool paused;
  final messages = <Map<String, Object?>>[];
  final puts = <String>[];
  Map<String, Object?>? conversation;
  int sessions = 0;
  final screenCalls = <String>[];
  final sessionBodies = <Map<String, dynamic>>[];
  Map<String, Object?>? colors;
  Future<void> Function()? beforeHandoffReply;
  final posted = <Map<String, dynamic>>[];

  Map<String, Object?> _conv() => conversation ??= {
    'id': 'c1',
    'state': 'bot',
    'lastSeq': 0,
    'customerReadSeq': 0,
    'agentReadSeq': 0,
    'customerDeliveredSeq': 0,
    'createdAt': DateTime.now().toIso8601String(),
  };

  @override
  Future<(int, String)> send(
    String method,
    Uri url,
    Map<String, String> headers, [
    String? body,
  ]) async {
    if (offline) throw Exception('offline');
    final b = body == null
        ? <String, dynamic>{}
        : jsonDecode(body) as Map<String, dynamic>;
    switch (url.path) {
      case '/v1/chat/session':
        sessions += 1;
        sessionBodies.add(b);
        if (paused) {
          return (402, jsonEncode({'error': 'chat_paused', 'state': 'paused'}));
        }
        return (
          200,
          jsonEncode({
            'token': 'cs1.t$sessions',
            'expiresAt': DateTime.now()
                .add(const Duration(hours: 1))
                .toIso8601String(),
            'state': 'trial',
            'theme': {
              'teamName': 'Acme',
              'accent': '#0E7C66',
              'greeting': 'Hi!',
              if (colors != null) 'palette': 'berry',
              if (colors != null) 'colors': colors,
            },
            'options': {'dataSaver': false},
            'conversations': [if (conversation != null) conversation],
          }),
        );
      case '/v1/chat/messages' when method == 'POST':
        posted.add(b);
        if (b['body'] == 'x' * 10) {
          return (400, jsonEncode({'error': 'too_long'}));
        }
        final again = messages
            .where((m) => m['clientId'] == b['clientId'])
            .firstOrNull;
        if (again != null) {
          return (
            200,
            jsonEncode({
              'conversation': _conv(),
              'messages': [again],
            }),
          );
        }
        final c = _conv();
        c['lastSeq'] = (c['lastSeq'] as int) + 1;
        final m = {
          'id': 'm${c['lastSeq']}',
          'seq': c['lastSeq'],
          'kind': b['kind'],
          'author': 'customer',
          'body': b['body'],
          'replyTo': b['replyTo'],
          'attachment': b['attachment'],
          'clientId': b['clientId'],
          'at': DateTime.now().toIso8601String(),
        };
        messages.add(m);
        return (
          200,
          jsonEncode({
            'conversation': c,
            'messages': [m],
          }),
        );
      case '/v1/chat/messages':
        return (
          200,
          jsonEncode({'conversation': conversation, 'messages': messages}),
        );
      case '/v1/chat/uploads':
        return (
          201,
          jsonEncode({
            'conversationId': _conv()['id'],
            'key': 'chat/p/c1/a.jpg',
            'url': 'https://storage.test/put',
          }),
        );
      case '/v1/chat/screen' || '/v1/chat/screen/frame':
        screenCalls.add('${url.path} ${b['action'] ?? b['frame']}');
        return (200, jsonEncode({'ok': true}));
      case '/v1/chat/handoff':
        conversation = {..._conv(), 'state': 'queued'};
        await beforeHandoffReply?.call();
        return (
          200,
          jsonEncode({
            'conversation': {..._conv(), 'state': 'queued'},
          }),
        );
      case '/v1/chat/end':
        conversation = {..._conv(), 'state': 'ended', 'endedBy': 'customer'};
        return (200, jsonEncode({'conversation': conversation}));
    }
    return (404, '{}');
  }

  @override
  Future<int> put(Uri url, Map<String, String> headers, Uint8List bytes) async {
    puts.add(url.toString());
    return 200;
  }
}

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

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

void main() {
  test(
    'the server palette is read and kept with the cache; the notification switch is sent and remembered',
    () async {
      final server = FakeChatServer()
        ..colors = {
          'light': _mode('#C02E6B', '#FFFFFF'),
          'dark': _mode('#8E2350', '#FFFFFF'),
        };
      final store = MemoryStore();
      final chat = await FtEngageChat.start(
        chatKey: 'ck_test_x',
        endpoint: 'https://api.test',
        store: store,
        http: server,
      );
      await settle();
      expect(chat.snapshot.theme.palette, 'berry');
      expect(chat.snapshot.theme.light?.header, '#C02E6B');
      expect(chat.snapshot.theme.dark?.header, '#8E2350');
      expect(chat.snapshot.notify, isTrue);
      expect(server.sessionBodies.last['notify'], isTrue);
      await chat.setNotifications(false);
      expect(chat.snapshot.notify, isFalse);
      expect(server.sessionBodies.last['notify'], isFalse);
      await chat.dispose();

      server.offline = true;
      final again = await FtEngageChat.start(
        chatKey: 'ck_test_x',
        endpoint: 'https://api.test',
        store: store,
        http: server,
      );
      expect(
        again.snapshot.notify,
        isFalse,
        reason: 'remembered on the device',
      );
      expect(
        again.snapshot.theme.light?.onHeader,
        '#FFFFFF',
        reason: 'colours come back from the cache while offline',
      );
      await again.dispose();
    },
  );

  test(
    'older servers send no colours, and a half-formed palette is ignored',
    () {
      expect(ChatTheme.fromJson({'accent': '#0E7C66'}).light, isNull);
      expect(
        ChatTheme.fromJson({
          'colors': {
            'light': {'header': '#000000'},
            'dark': _mode('#111111', '#FFFFFF'),
          },
        }).light,
        isNull,
      );
    },
  );

  test(
    'the AI shows as typing in a chat it is answering; a rep shows by name',
    () async {
      final server = FakeChatServer();
      final chat = await FtEngageChat.start(
        chatKey: 'ck_test_x',
        endpoint: 'https://api.test',
        store: MemoryStore(),
        http: server,
      );
      chat.send('Hello');
      await settle();
      chat.debugLiveEvent({
        'type': 'typing',
        'side': 'agent',
        'name': null,
        'on': true,
      });
      expect(chat.snapshot.agentTyping, 'AI assistant');
      chat.debugLiveEvent({
        'type': 'message',
        'message': {
          'id': 'm9',
          'seq': 9,
          'kind': 'text',
          'author': 'bot',
          'authorName': null,
          'body': 'We open at 8am.',
          'at': DateTime.now().toIso8601String(),
        },
      });
      expect(chat.snapshot.agentTyping, isNull, reason: 'the answer clears it');
      chat.debugLiveEvent({
        'type': 'message',
        'message': {
          'id': 'm10',
          'seq': 10,
          'kind': 'text',
          'author': 'agent',
          'authorName': 'Ada',
          'authorAvatarUrl': 'https://api.test/v1/chat/avatar/p/u?v=1',
          'body': 'Hi',
          'at': DateTime.now().toIso8601String(),
        },
      });
      expect(chat.snapshot.messages.last.authorAvatarUrl, contains('/avatar/'));
      await chat.dispose();
    },
  );

  test(
    'offline: the message waits on the device and is sent once after a restart',
    () async {
      final server = FakeChatServer()..offline = true;
      final store = MemoryStore();
      final chat = await FtEngageChat.start(
        chatKey: 'ck_test_x',
        endpoint: 'https://api.test',
        store: store,
        http: server,
      );
      await settle();
      chat.send('Transfer failed');
      await settle();
      expect(chat.snapshot.status, 'offline');
      expect(chat.snapshot.messages.last.pending, isTrue);
      await chat.dispose();

      server.offline = false;
      final again = await FtEngageChat.start(
        chatKey: 'ck_test_x',
        endpoint: 'https://api.test',
        store: store,
        http: server,
      );
      expect(
        again.snapshot.messages.last.body,
        'Transfer failed',
        reason: 'shown from the cache at once',
      );
      await settle();
      expect(server.messages, hasLength(1));
      expect(again.snapshot.messages.last.pending, isFalse);
      await again.dispose();
    },
  );

  test('paused companies show paused, and nothing is sent', () async {
    final server = FakeChatServer(paused: true);
    final chat = await FtEngageChat.start(
      chatKey: 'ck_test_x',
      endpoint: 'https://api.test',
      http: server,
    );
    await settle();
    expect(chat.snapshot.status, 'paused');
    chat.send('hi');
    await settle();
    expect(server.messages, isEmpty);
    await chat.dispose();
  });

  test(
    'pictures upload straight to storage; ended chats lock and a new chat starts next',
    () async {
      final server = FakeChatServer();
      final chat = await FtEngageChat.start(
        chatKey: 'ck_test_x',
        endpoint: 'https://api.test',
        http: server,
      );
      await settle();
      chat.sendMedia(
        'image',
        Uint8List.fromList([1, 2, 3]),
        'image/jpeg',
        extra: const ChatAttachment(key: '', mime: 'image/jpeg', w: 4, h: 3),
      );
      await settle();
      expect(server.puts, ['https://storage.test/put']);
      expect(
        (server.messages.single['attachment'] as Map)['key'],
        'chat/p/c1/a.jpg',
      );
      expect((server.messages.single['attachment'] as Map)['w'], 4);
      await chat.end();
      expect(chat.snapshot.conversation?.ended, isTrue);
      chat.send('ignored');
      await settle();
      expect(server.messages, hasLength(1), reason: 'locked');
      chat.startNewChat();
      expect(chat.snapshot.earlier.single.id, 'c1');
      await chat.dispose();
    },
  );

  test('merging swaps the pending copy for the stored message', () {
    final now = DateTime(2026, 12, 8);
    final merged = mergeChatMessages(
      [
        ChatMessage(
          id: 'x',
          seq: 0,
          kind: 'text',
          author: 'customer',
          body: 'hi',
          at: now,
          clientId: 'k',
          pending: true,
        ),
      ],
      [
        ChatMessage(
          id: 'm1',
          seq: 1,
          kind: 'text',
          author: 'customer',
          body: 'hi',
          at: now,
          clientId: 'k',
        ),
      ],
    );
    expect(merged.map((m) => m.id), ['m1']);
  });

  test(
    'a reply to a message still sending points at its stored copy, and a refused message leaves the queue',
    () async {
      final server = FakeChatServer();
      final chat = await FtEngageChat.start(
        chatKey: 'ck_test_x',
        endpoint: 'https://api.test',
        http: server,
      );
      chat.send('first');
      final pendingId = chat.snapshot.messages.first.id;
      chat.send('quoting the first', replyTo: pendingId);
      chat.send('x' * 10);
      chat.send('after the refused one');
      for (var i = 0; i < 40 && server.messages.length < 3; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(server.messages[1]['replyTo'], 'm1');
      expect(chat.snapshot.messages.map((m) => m.body), [
        'first',
        'quoting the first',
        'after the refused one',
        'x' * 10,
      ]);
      expect(chat.snapshot.messages.last.failed, isTrue);
      expect(chat.snapshot.error, 'too_long');
      expect(chat.snapshot.messages.every((m) => !m.pending), isTrue);
      chat.dispose();
    },
  );

  test(
    'screen sharing: the ask shows, agreeing sends frames, pointing shows, and stopping ends it',
    () async {
      final server = FakeChatServer();
      final chat = await FtEngageChat.start(
        chatKey: 'ck_test_x',
        endpoint: 'https://api.test',
        http: server,
      );
      chat.send('The pay button does nothing');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(await chat.sendScreenFrame('data:image/png;base64,AA=='), isFalse);
      chat.debugLiveEvent({'type': 'screen', 'action': 'ask', 'data': 'Ada'});
      expect(chat.snapshot.screen, 'asked');
      expect(chat.snapshot.screenAskedBy, 'Ada');
      await chat.answerScreenShare(accept: true);
      expect(chat.snapshot.screen, 'on');
      expect(await chat.sendScreenFrame('data:image/png;base64,AA=='), isTrue);
      chat.debugLiveEvent({
        'type': 'screen',
        'action': 'point',
        'data': '0.5000,0.2500',
      });
      expect(chat.snapshot.point?.x, 0.5);
      expect(chat.snapshot.point?.y, 0.25);
      await chat.stopScreenShare();
      expect(chat.snapshot.screen, isNull);
      expect(server.screenCalls, [
        '/v1/chat/screen accept',
        '/v1/chat/screen/frame data:image/png;base64,AA==',
        '/v1/chat/screen stop',
      ]);
      chat.debugLiveEvent({'type': 'screen', 'action': 'ask', 'data': ''});
      await chat.answerScreenShare(accept: false);
      expect(chat.snapshot.screen, isNull);
      expect(server.screenCalls.last, '/v1/chat/screen decline');
      chat.dispose();
    },
  );

  test(
    'a handoff reply that arrives after a person took the chat does not put it back in the queue',
    () async {
      final server = FakeChatServer();
      final chat = await FtEngageChat.start(
        chatKey: 'ck_test_x',
        endpoint: 'https://api.test',
        http: server,
      );
      chat.send('Hello');
      await settle();
      server.beforeHandoffReply = () async => chat.debugLiveEvent({
        'type': 'conversation',
        'conversation': {
          'id': 'c1',
          'state': 'agent',
          'agentName': 'Ada',
          'lastSeq': 1,
          'customerReadSeq': 0,
          'agentReadSeq': 0,
          'customerDeliveredSeq': 0,
        },
      });
      await chat.talkToPerson();
      expect(chat.snapshot.conversation?.state, 'agent');
      expect(chat.snapshot.conversation?.agentName, 'Ada');
      await chat.dispose();
    },
  );

  test(
    'a handoff reply moves a bot chat to the queue when nothing newer has happened',
    () async {
      final server = FakeChatServer();
      final chat = await FtEngageChat.start(
        chatKey: 'ck_test_x',
        endpoint: 'https://api.test',
        http: server,
      );
      chat.send('Hello');
      await settle();
      expect(chat.snapshot.conversation?.state, 'bot');
      await chat.talkToPerson();
      expect(chat.snapshot.conversation?.state, 'queued');
      await chat.dispose();
    },
  );

  test(
    'an earlier chat can be read, and a chat that cannot be read gives nothing',
    () async {
      final server = FakeChatServer();
      final chat = await FtEngageChat.start(
        chatKey: 'ck_test_x',
        endpoint: 'https://api.test',
        http: server,
      );
      chat.send('Hello');
      await settle();
      final read = await chat.transcript('c1');
      expect(read.map((m) => m.body), ['Hello']);
      server.offline = true;
      expect(await chat.transcript('c1'), isEmpty);
      await chat.dispose();
    },
  );

  test(
    'a chat started with a name and email sends them with its messages, so the team sees who it is',
    () async {
      final server = FakeChatServer();
      final chat = await FtEngageChat.start(
        chatKey: 'ck_test_x',
        endpoint: 'https://api.test',
        http: server,
        name: 'Ada Obi',
        email: 'ada@example.com',
      );
      chat.send('Hello');
      await settle();
      expect(server.posted.single['name'], 'Ada Obi');
      expect(server.posted.single['email'], 'ada@example.com');
      await chat.dispose();

      final plain = FakeChatServer();
      final anonymous = await FtEngageChat.start(
        chatKey: 'ck_test_x',
        endpoint: 'https://api.test',
        http: plain,
      );
      anonymous.send('Hello');
      await settle();
      expect(plain.posted.single.containsKey('name'), isFalse);
      expect(plain.posted.single.containsKey('email'), isFalse);
      await anonymous.dispose();
    },
  );
}
