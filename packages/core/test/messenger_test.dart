import 'dart:typed_data';

import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

import 'messenger_support.dart';

class _Audio implements CallAudio {
  _Audio(this.signal);
  final CallSignal signal;
  final handled = <String>[];
  bool? offered;
  bool closed = false;

  @override
  Future<void> start(
    List<Map<String, dynamic>> iceServers, {
    required bool offerer,
  }) async => offered = offerer;

  @override
  Future<void> handle(String kind, String data) async => handled.add(kind);

  @override
  Stream<bool> get connected => const Stream.empty();

  @override
  void mute(bool muted) {}

  @override
  Future<void> speaker(bool on) async {}

  @override
  Future<void> close() async => closed = true;
}

void main() {
  late MessengerServer server;
  late MemoryStore store;
  late FtEngageChat chat;
  late EngageMessengerData data;

  setUp(() async {
    server = MessengerServer();
    store = MemoryStore();
    chat = await startChat(server, store);
    await settle();
    data = EngageMessengerData(chat, jitter: () => Duration.zero);
    await data.start();
  });

  tearDown(() async {
    await data.dispose();
    await chat.dispose();
  });

  test('asks as a messenger and reads features and badges', () async {
    expect(server.bodies['POST /v1/chat/session']!['client'], {'messenger': 1});
    final s = data.snapshot;
    expect(s.status, 'ready');
    expect(s.features.calls, isTrue);
    expect(s.features.order.map((t) => t.name), ['chats', 'calls', 'updates']);
    expect(s.badges.missedCalls, 1);
    expect(s.teamOnline, isTrue);
  });

  test('unknown team presence and inbox count stay unknown', () async {
    server.replies['GET /v1/chat/state'] = (
      200,
      fixture('chatstate-unknownteam')
        ..['badges'] = fixture('chatbadges-unknowninbox'),
    );
    await data.loadState();
    expect(data.snapshot.teamOnline, isNull);
    expect(data.snapshot.badges.inbox, isNull);
  });

  test('call list keeps direction and unanswered length unknown', () async {
    await data.loadCalls();
    final calls = data.snapshot.calls!;
    expect(calls.map((c) => c.direction.name), [
      'received',
      'missed',
      'dialled',
    ]);
    expect(calls[1].seconds, isNull);
    await data.loadCalls(filter: CallFilter.missed);
    expect(server.requests.last, 'GET /v1/chat/calls?filter=missed');
  });

  test('history, search and unknown presence', () async {
    await data.loadHistory(query: 'reversal');
    expect(server.requests.last, 'GET /v1/chat/history?q=reversal');
    expect(data.snapshot.history!.first.unread, 2);
    expect(data.snapshot.history!.last.agentOnline, isNull);
  });

  test('reading an update lowers the badge and tells the server', () async {
    await data.loadInbox();
    final id = data.snapshot.inbox!.single.id;
    await data.readInbox([id]);
    expect(data.snapshot.badges.inbox, 0);
    expect(server.bodies['POST /v1/chat/inbox/read'], {
      'ids': [id],
    });
  });

  test('an overview event reads again only what is shown', () async {
    await data.loadCalls();
    server.requests.clear();
    data.overview(['calls']);
    await settle();
    expect(server.requests, contains('GET /v1/chat/state'));
    expect(server.requests, contains('GET /v1/chat/calls?filter=all'));
    expect(server.requests, isNot(contains('GET /v1/chat/inbox')));
  });

  test('walkthrough progress is kept offline and sent later', () async {
    expect(await data.tourDue(), isTrue);
    server.down = true;
    await data.saveTour('skipped', 3);
    expect(await data.tourDue(), isFalse);
    server.down = false;
    data.overview(['tour']);
    await settle();
    expect(server.bodies['PUT /v1/chat/tour'], {
      'version': 1,
      'status': 'skipped',
      'step': 3,
    });
  });

  test('a restart without network shows what was saved', () async {
    await data.loadCalls();
    server.down = true;
    final again = EngageMessengerData(chat);
    await again.start();
    expect(again.snapshot.status, 'offline');
    expect(again.snapshot.calls, hasLength(3));
    await again.signOut();
    expect(again.snapshot.calls, isNull);
  });

  test('a paused session is paused, not offline', () async {
    server.replies['GET /v1/chat/state'] = (
      200,
      fixture('chatstate-quiet')..['state'] = 'paused',
    );
    await data.loadState();
    expect(data.snapshot.status, 'paused');
  });

  test('an older server leaves only chats', () async {
    final old = MessengerServer();
    final session = fixture('chatsession-messenger')
      ..remove('features')
      ..remove('badges')
      ..['expiresAt'] = DateTime.now()
          .add(const Duration(hours: 1))
          .toIso8601String();
    old.replies['POST /v1/chat/session'] = (200, session);
    old.replies['GET /v1/chat/state'] = (404, {'error': 'not_found'});
    final c = await startChat(old, MemoryStore());
    final d = EngageMessengerData(c);
    await d.start();
    expect(d.snapshot.status, 'ready');
    expect(d.snapshot.features.order, [MessengerTab.chats]);
    expect(d.snapshot.features.calls, isFalse);
    await d.dispose();
    await c.dispose();
  });

  test('highlight, clear and the team screen follow the events', () async {
    await settle();
    chat.debugLiveEvent(fixture('chatevent-screen-highlight'));
    expect(chat.snapshot.highlight, isNotNull);
    chat.debugLiveEvent(fixture('chatevent-screen-clear'));
    expect(chat.snapshot.highlight, isNull);
    chat.debugLiveEvent(fixture('chatevent-screen-agenton'));
    await settle();
    expect(server.bodies['POST /v1/chat/screen']!['action'], 'viewing');
    chat.debugLiveEvent(fixture('chatevent-screen-agentframe'));
    expect(chat.snapshot.agentFrame, startsWith('data:image/'));
    chat.debugLiveEvent(fixture('chatevent-screen-agentoff'));
    expect(chat.snapshot.agentFrame, isNull);
  });

  test('sharing unasked offers first, then accepts with the tools', () async {
    await settle();
    server.requests.clear();
    await chat.shareScreen(tools: ['point', 'highlight']);
    expect(
      server.requests.where((r) => r == 'POST /v1/chat/screen'),
      hasLength(2),
    );
    expect(server.bodies['POST /v1/chat/screen']!['action'], 'accept');
    expect(server.bodies['POST /v1/chat/screen']!['tools'], [
      'point',
      'highlight',
    ]);
    await chat.stopScreenShare();
  });

  test(
    'a paused session sends nothing to chat routes until reopened',
    () async {
      final paused = MessengerServer();
      final session = fixture('chatsession-messenger')
        ..['state'] = 'paused'
        ..['conversations'] = <Object>[]
        ..['expiresAt'] = DateTime.now()
            .add(const Duration(hours: 1))
            .toIso8601String();
      paused.replies['POST /v1/chat/session'] = (200, session);
      paused.replies['GET /v1/chat/state'] = (
        200,
        fixture('chatstate-quiet')..['state'] = 'paused',
      );
      final c = await startChat(paused, MemoryStore());
      final d = EngageMessengerData(c, jitter: () => Duration.zero);
      await d.start();
      c.send('held back');
      c.show();
      await settle();
      Iterable<String> chatRoutes() => paused.requests.where(
        (r) =>
            r.contains('/v1/chat/messages') ||
            r.contains('/v1/chat/history') ||
            r.contains('/v1/chat/read'),
      );
      expect(chatRoutes(), isEmpty);
      expect(c.snapshot.status, 'paused');
      session.remove('state');
      paused.replies['GET /v1/chat/state'] = (200, fixture('chatstate-quiet'));
      d.overview(['settings']);
      await settle();
      await settle();
      expect(d.snapshot.status, 'ready');
      expect(chatRoutes(), isNotEmpty);
      await d.dispose();
      await c.dispose();
    },
  );

  test('a refused upload fails that item and the queue goes on', () async {
    server.replies['POST /v1/chat/uploads'] = (
      403,
      {'error': 'attachments_off'},
    );
    server.replies['POST /v1/chat/messages'] = (
      200,
      {
        'conversation':
            (fixture('chatsession-messenger')['conversations'] as List).first,
        'messages': <Object>[],
      },
    );
    server.requests.clear();
    chat.sendMedia('image', Uint8List(4), 'image/jpeg');
    chat.send('after the refused one');
    await settle();
    await settle();
    expect(
      server.requests.where((r) => r == 'POST /v1/chat/uploads'),
      hasLength(1),
    );
    expect(server.requests, contains('POST /v1/chat/messages'));
    final failed = chat.snapshot.messages.where((m) => m.failed).single;
    expect(failed.pending, isFalse);
    expect(failed.kind, 'image');
    expect(chat.snapshot.error, 'attachments_off');
    await chat.remove(failed.id);
    expect(chat.snapshot.messages.where((m) => m.failed), isEmpty);
  });

  test('presence that is not refreshed becomes unknown', () async {
    final d = EngageMessengerData(
      chat,
      presenceFor: const Duration(milliseconds: 30),
    );
    await d.loadState();
    await d.loadHistory();
    expect(d.snapshot.teamOnline, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(d.snapshot.teamOnline, isNull);
    expect(d.snapshot.history!.every((h) => h.agentOnline == null), isTrue);
    await d.dispose();
  });

  test('an inbox that needs sign in does not block the rest', () async {
    server.replies['GET /v1/chat/inbox'] = (
      403,
      {'error': 'identity_required'},
    );
    await data.loadInbox();
    expect(data.snapshot.inboxSignIn, isTrue);
    expect(data.snapshot.status, 'ready');
  });

  group('calls', () {
    late FakeChannel channel;
    late MessengerSocket socket;
    late _Audio audio;
    late MessengerCall call;

    setUp(() {
      channel = FakeChannel();
      socket = MessengerSocket(
        Uri.parse('wss://example.com/graphql'),
        data.api.token,
        connect: (_) => channel,
      );
      call = MessengerCall(data.api, socket, (s) => audio = _Audio(s));
      server.replies['POST /v1/chat/calls'] = (
        201,
        fixture('chatcallaction-ringing'),
      );
    });

    tearDown(() => socket.close());

    test('places a call, relays signals and ends it', () async {
      await call.start('6f1d2b34-5c6e-4f70-8a91-0b2c3d4e5f60');
      await settle();
      expect(audio.offered, isFalse);
      expect(
        channel.sent.first['payload'],
        containsPair('chatToken', isNotNull),
      );
      await audio.signal('answer', '{}');
      channel.event('callSignals', {'kind': 'offer', 'data': '{}'});
      await settle();
      expect(audio.handled, ['offer']);
      await call.end();
      expect(channel.signals, ['answer', 'hangup']);
      expect(server.requests.last, endsWith('/end'));
      expect(audio.closed, isTrue);
      expect(call.phase, CallPhase.ended);
    });

    test('a refusal is told, not thrown', () async {
      server.replies['POST /v1/chat/calls'] = (409, {'error': 'no_agent'});
      await call.start('6f1d2b34-5c6e-4f70-8a91-0b2c3d4e5f60');
      expect(call.phase, CallPhase.refused);
      expect(call.refusal, 'no_agent');
    });
  });
}
