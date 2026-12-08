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
