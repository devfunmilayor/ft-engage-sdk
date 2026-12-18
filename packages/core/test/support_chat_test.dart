import 'dart:convert';

import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

import 'support.dart';

class ChatTransport implements Transport, ReadTransport {
  String feed = '{}';
  final reads = <Uri>[];
  final sent = <(Uri, String)>[];
  TransportResponse Function(Uri url, String body) respond = (_, _) =>
      const TransportResponse(200, '{}');

  @override
  Future<TransportResponse> get(Uri url, Map<String, String> headers) async {
    reads.add(url);
    return TransportResponse(200, feed);
  }

  @override
  Future<TransportResponse> post(
    Uri url,
    Map<String, String> headers,
    String body,
  ) async {
    sent.add((url, body));
    return url.path.startsWith('/v1/support')
        ? respond(url, body)
        : const TransportResponse(200, '{}');
  }
}

void main() {
  callTests();
  test(
    'the chat is read for this install, messages are sent, and the AI reply comes back with them',
    () async {
      final t = ChatTransport()
        ..feed = jsonEncode({
          'conversation': {'id': 'c1', 'status': 'bot', 'withPerson': false},
          'messages': [
            {
              'id': 'm1',
              'author': 'customer',
              'body': 'Hi',
              'at': '2026-12-08T10:00:00Z',
            },
            {
              'id': 'm2',
              'author': 'bot',
              'body': 'Hello! How can we help?',
              'at': '2026-12-08T10:00:01Z',
            },
            {'id': 'bad'},
          ],
        });
      final client = await EngageClient.create(
        config: EngageConfig(
          publicKey: testKey,
          endpoint: Uri.parse('https://api.example.com'),
          flushInterval: null,
        ),
        transport: t,
        storage: MemoryStore(),
        ids: CountingIds(),
      );
      final chat = (await client.supportChat())!;
      expect(t.reads.single.path, '/v1/support/chat');
      expect(t.reads.single.queryParameters['installId'], isNotEmpty);
      expect(chat.status, 'bot');
      expect(chat.messages.map((m) => m.author), ['customer', 'bot']);
      expect(chat.messages.first.mine, isTrue);

      t.respond = (url, body) => TransportResponse(
        200,
        jsonEncode({
          'conversation': {'id': 'c1', 'status': 'bot'},
          'messages': [
            {
              'id': 'm2',
              'author': 'bot',
              'body': 'Hello! How can we help?',
              'at': '2026-12-08T10:00:01Z',
            },
            {
              'id': 'm3',
              'author': 'customer',
              'body': 'My transfer failed',
              'at': '2026-12-08T10:01:00Z',
            },
            {
              'id': 'm4',
              'author': 'bot',
              'body': 'Sorry about that.',
              'at': '2026-12-08T10:01:01Z',
            },
          ],
        }),
      );
      final after = (await client.sendSupportMessage(
        '  My transfer failed ',
        current: chat,
      ))!;
      expect(jsonDecode(t.sent.last.$2)['body'], 'My transfer failed');
      expect(after.messages.map((m) => m.id), [
        'm1',
        'm2',
        'm3',
        'm4',
      ], reason: 'no duplicates');
      expect(await client.sendSupportMessage('   '), isNull);

      t.respond = (url, body) =>
          const TransportResponse(402, '{"error":"support_limit_reached"}');
      expect(await client.talkToPerson(), Handoff.teamUnavailable);
      t.respond = (url, body) => const TransportResponse(
        200,
        '{"conversation":{"id":"c1","status":"queued"}}',
      );
      expect(await client.talkToPerson(), Handoff.connecting);
      expect(t.sent.last.$1.path, '/v1/support/chat/handoff');
      expect(
        client.watchSupportChat(),
        emitsDone,
        reason: 'no live endpoint configured',
      );
    },
  );
}

Future<EngageClient> _callClient(ChatTransport t) => EngageClient.create(
  config: EngageConfig(
    publicKey: testKey,
    endpoint: Uri.parse('https://api.example.com'),
    flushInterval: null,
  ),
  transport: t,
  storage: MemoryStore(),
  ids: CountingIds(),
);

void callTests() {
  test(
    'asking to call the team gives the call, or the reason there is none',
    () async {
      final t = ChatTransport();
      final client = await _callClient(t);
      t.respond = (_, _) => TransportResponse(
        201,
        jsonEncode({
          'call': {'id': 'k1', 'recorded': true},
          'iceServers': [
            {
              'urls': ['stun:stun.example.com'],
            },
          ],
        }),
      );
      final ok = await client.placeSupportCall();
      expect([ok.ok, ok.callId, ok.refusal], [true, 'k1', null]);
      expect(ok.merged, isFalse);
      expect(ok.iceServers.single['urls'], ['stun:stun.example.com']);
      expect((await client.startSupportCall())!.$1, 'k1');

      t.respond = (_, _) => TransportResponse(
        200,
        jsonEncode({
          'call': {'id': 'k1'},
          'iceServers': <Object>[],
          'merged': true,
        }),
      );
      final joined = await client.placeSupportCall();
      expect(
        [joined.ok, joined.callId, joined.merged],
        [true, 'k1', true],
        reason: 'both sides calling at once is one call, and this side answers',
      );

      Future<CallRefusal?> refusedWith(int status, String error) async {
        t.respond = (_, _) =>
            TransportResponse(status, jsonEncode({'error': error}));
        return (await client.placeSupportCall()).refusal;
      }

      expect(await refusedWith(409, 'needs_an_agent'), CallRefusal.needsAgent);
      expect(
        await refusedWith(402, 'call_minutes_used_up'),
        CallRefusal.minutesUsedUp,
      );
      expect(
        await refusedWith(503, 'recording_unavailable'),
        CallRefusal.notRecordable,
      );
      expect(await refusedWith(404, 'no_conversation'), CallRefusal.noChat);
      expect(await refusedWith(409, 'already_on_a_call'), CallRefusal.busy);
      expect(await refusedWith(500, 'boom'), CallRefusal.unavailable);
      t.respond = (_, _) => const TransportResponse(502, 'not json');
      expect(
        (await client.placeSupportCall()).refusal,
        CallRefusal.unavailable,
      );
      expect(await client.startSupportCall(), isNull);
    },
  );

  test(
    'answering a call waits for the team to set up its recording, then connects',
    () async {
      final t = ChatTransport();
      final client = await _callClient(t);
      var tries = 0;
      t.respond = (_, _) {
        tries += 1;
        return tries < 3
            ? TransportResponse(
                409,
                jsonEncode({'error': 'recording_required'}),
              )
            : TransportResponse(
                200,
                jsonEncode({
                  'iceServers': [
                    {
                      'urls': ['stun:a'],
                    },
                  ],
                }),
              );
      };
      final ice = await client.answerSupportCall(
        'k1',
        retryEvery: Duration.zero,
      );
      expect(tries, 3);
      expect(ice!.single['urls'], ['stun:a']);

      tries = 0;
      t.respond = (_, _) {
        tries += 1;
        return TransportResponse(409, jsonEncode({'error': 'not_ringing'}));
      };
      expect(
        await client.answerSupportCall('k1', retryEvery: Duration.zero),
        isNull,
      );
      expect(tries, 1, reason: 'any other refusal is final');

      tries = 0;
      t.respond = (_, _) {
        tries += 1;
        return TransportResponse(
          409,
          jsonEncode({'error': 'recording_required'}),
        );
      };
      expect(
        await client.answerSupportCall('k1', retryEvery: Duration.zero),
        isNull,
      );
      expect(tries, 8, reason: 'it gives up after a few seconds');
    },
  );
}
