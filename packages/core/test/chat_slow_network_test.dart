import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

import 'messenger_support.dart';

Map<String, Object?> conversation(String id) => {
  'id': id,
  'state': 'agent',
  'createdAt': '2027-01-01T10:00:00.000Z',
  'lastSeq': 1,
};

/// Two open chats, answers that can be held back, and a record of where each message went.
class SlowServer implements ChatHttp {
  final sentTo = <String?>[];
  final held = <String, Completer<void>>{};
  var sessionChats = ['a', 'b'];
  bool down = false;

  Completer<void> hold(String key) => held[key] = Completer<void>();

  @override
  Future<(int, String)> send(
    String method,
    Uri url,
    Map<String, String> headers, [
    String? body,
  ]) async {
    if (down) throw const SocketException('down');
    final asked = url.queryParameters['conversationId'] ?? '';
    final query = url.queryParameters['q'] ?? '';
    final key = '$method ${url.path} $asked$query'.trim();
    await held.remove(key)?.future;
    Object out = <String, Object>{};
    switch ('$method ${url.path}') {
      case 'POST /v1/chat/session':
        out = {
          'token': 't',
          'expiresAt': '2099-01-01T00:00:00.000Z',
          'state': 'active',
          'theme': <String, Object>{},
          'options': <String, Object>{},
          'conversations': [for (final id in sessionChats) conversation(id)],
        };
      case 'GET /v1/chat/history':
        out = {
          'chats': [
            {'id': 'found_$query', 'state': 'agent'},
          ],
        };
      case 'GET /v1/chat/messages':
        final id = asked.isEmpty ? 'a' : asked;
        out = {
          'conversation': conversation(id),
          'messages': [
            {
              'id': 'm_$id',
              'seq': 1,
              'kind': 'text',
              'author': 'agent',
              'body': 'hello from $id',
              'at': '2027-01-01T10:00:00.000Z',
            },
          ],
          'more': false,
        };
      case 'POST /v1/chat/messages':
        final j = jsonDecode(body!) as Map<String, dynamic>;
        sentTo.add(j['conversationId'] as String?);
        out = {
          'conversation': conversation(j['conversationId'] as String? ?? 'n'),
          'messages': <Object>[],
        };
    }
    return (200, jsonEncode(out));
  }

  @override
  Future<int> put(
    Uri url,
    Map<String, String> headers,
    Uint8List bytes,
  ) async => 200;
}

void main() {
  late SlowServer server;
  late FtEngageChat chat;

  setUp(() async {
    server = SlowServer();
    chat = await FtEngageChat.start(
      chatKey: 'ck_test_x',
      endpoint: 'https://api.test',
      http: server,
    );
    await settle();
    await chat.view('a');
    await settle();
  });

  tearDown(() => chat.dispose());

  test('a message goes to the chat it was written in', () async {
    server.down = true;
    chat.send('for a');
    await settle();
    server.down = false;
    await chat.view('b');
    await chat.refresh();
    await settle();

    expect(server.sentTo, ['a']);
    expect(chat.snapshot.conversation?.id, 'b');
    expect(chat.snapshot.messages.map((m) => m.body), ['hello from b']);
  });

  test('a late reply does not bring back the chat that was left', () async {
    final late = server.hold('GET /v1/chat/messages a');
    final refreshing = chat.refresh();
    await settle();
    await chat.view('b');
    late.complete();
    await refreshing;
    await settle();

    expect(chat.snapshot.conversation?.id, 'b');
    expect(chat.snapshot.messages.map((m) => m.body), ['hello from b']);
  });

  test('while an older chat is loading, no other chat is shown', () async {
    final slow = server.hold('GET /v1/chat/messages old');
    final viewing = chat.view('old');
    await chat.refresh();
    expect(chat.snapshot.conversation, isNull);
    slow.complete();
    await viewing;
    expect(chat.snapshot.conversation?.id, 'old');
  });

  test('a new chat is not replaced by a late reply', () async {
    final late = server.hold('GET /v1/chat/messages a');
    final refreshing = chat.refresh();
    await settle();
    chat.openNewConversation();
    late.complete();
    await refreshing;

    expect(chat.snapshot.conversation, isNull);
  });

  test('a slow search does not replace the one typed after it', () async {
    final data = EngageMessengerData(chat, socket: null);
    final late = server.hold('GET /v1/chat/history re');
    final first = data.loadHistory(query: 're');
    await settle();
    await data.loadHistory(query: 'refund');
    late.complete();
    await first;

    expect(data.snapshot.query, 'refund');
    expect(data.snapshot.history!.single.id, 'found_refund');
    await data.dispose();
  });

  test(
    'messages queued for a new chat stay on screen while it is made',
    () async {
      server.sessionChats = [];
      chat.openNewConversation();
      server.down = true;
      chat.send('one');
      chat.send('two');
      await settle();
      server.down = false;
      final gate = <List<String>>[];
      final sub = chat.changes.listen((s) {
        if (s.conversation?.id == 'n') {
          gate.add([for (final m in s.messages) m.body]);
        }
      });
      await chat.refresh();
      await settle();
      await sub.cancel();

      expect(server.sentTo, [null, 'n']);
      expect(gate.first, contains('two'));
    },
  );
}
