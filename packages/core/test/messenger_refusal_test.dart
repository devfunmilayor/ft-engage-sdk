import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

import 'messenger_support.dart';

void main() {
  late MessengerServer server;
  late MemoryStore store;

  Future<FtEngageChat> start(String? user) => FtEngageChat.start(
    chatKey: 'ck_test_x',
    endpoint: 'https://example.com',
    store: store,
    installId: 'inst_1',
    http: server,
    userId: user,
  );

  setUp(() {
    server = MessengerServer();
    store = MemoryStore();
  });

  const refused = (403, {'error': 'identity_required'});

  test('a refused chat list is not undone by the next state answer', () async {
    server.replies['GET /v1/chat/history'] = refused;
    final chat = await start('ada');
    final data = EngageMessengerData(chat, socket: null);
    await data.start();
    final seen = <String>[];
    final sub = data.changes.listen((s) => seen.add(s.status));

    await data.loadHistory();
    await data.loadState();
    await data.loadState();

    expect(data.snapshot.status, 'signin');
    expect(seen.skipWhile((s) => s != 'signin').toSet(), {'signin'});
    await sub.cancel();
    await data.dispose();
  });

  test(
    'trying again brings the chats back once the server allows it',
    () async {
      final good = server.replies['GET /v1/chat/history']!;
      server.replies['GET /v1/chat/history'] = refused;
      final chat = await start('ada');
      final data = EngageMessengerData(chat, socket: null);
      await data.start();
      await data.loadState();
      await data.loadHistory();
      expect(data.snapshot.status, 'signin');

      server.replies['GET /v1/chat/history'] = good;
      await data.reload();
      await settle();
      await settle();

      expect(data.snapshot.status, 'ready');
      expect(data.snapshot.history, isNotEmpty);
      await data.dispose();
    },
  );

  Future<void> leaveBehind(String? user) async {
    final session = server.replies['POST /v1/chat/session']!;
    final first = await start(user);
    await settle();
    await first.refresh();
    await settle();
    expect(first.snapshot.conversation, isNotNull);
    server.down = true;
    first.send('only mine');
    await settle();
    await first.dispose();
    server.replies['POST /v1/chat/session'] = session;
  }

  for (final next in ['bayo', null]) {
    test(
      'chats kept on the phone are not shown to ${next ?? 'a signed out visitor'}',
      () async {
        await leaveBehind('ada');
        final chat = await start(next);

        expect(chat.snapshot.conversation, isNull);
        expect(chat.snapshot.messages, isEmpty);
        server.down = false;
        await chat.refresh();
        await settle();
        expect(
          server.requests.where((r) => r.startsWith('POST /v1/chat/messages')),
          isEmpty,
          reason: 'an unsent message belongs to the person who wrote it',
        );
        await chat.dispose();
      },
    );
  }

  test(
    'the same person, or a visitor who signs in, keeps what is on the phone',
    () async {
      await leaveBehind('ada');
      final again = await start('ada');
      expect(again.snapshot.messages.map((m) => m.body), contains('only mine'));
      await again.dispose();

      store = MemoryStore();
      server.down = false;
      await leaveBehind(null);
      final signedIn = await start('ada');
      expect(
        signedIn.snapshot.messages.map((m) => m.body),
        contains('only mine'),
      );
      await signedIn.dispose();
    },
  );
}
