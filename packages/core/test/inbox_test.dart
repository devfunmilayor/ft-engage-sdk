import 'dart:convert';

import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

import 'in_app_test.dart' show ReadingTransport;
import 'support.dart';

void main() {
  test(
    'the inbox is read for this install, and read or remove calls tell the server',
    () async {
      final reading = ReadingTransport()
        ..feed = jsonEncode({
          'unread': 1,
          'messages': [
            {
              'id': 'm1',
              'title': 'Your card',
              'body': 'Order it',
              'imageUrl': 'https://cdn.example.com/c.png',
              'deepLink': 'kudi://cards',
              'createdAt': '2026-12-02T10:00:00Z',
              'read': false,
            },
            {'id': 'm2', 'title': 'Old', 'read': true},
            {'title': 'no id'},
          ],
        });
      final client = await EngageClient.create(
        config: EngageConfig(
          publicKey: testKey,
          endpoint: Uri.parse('https://api.example.com'),
          flushInterval: null,
        ),
        transport: reading,
        storage: MemoryStore(),
        ids: CountingIds(),
      );
      final inbox = await client.inbox();
      expect(inbox!.messages.map((m) => m.id), ['m1', 'm2']);
      expect(
        [
          inbox.unread,
          inbox.messages.first.deepLink,
          inbox.messages.first.createdAt?.toUtc().hour,
        ],
        [1, 'kudi://cards', 10],
      );
      expect(reading.reads.last.path, '/v1/inbox');
      expect(await client.markInboxRead(['m1']), isTrue);
      expect(await client.removeFromInbox(['m2']), isTrue);
      expect(await client.markInboxRead([]), isFalse);
      final posts = reading.calls
          .where((c) => c.url.path.startsWith('/v1/inbox/'))
          .toList();
      expect(posts.map((c) => c.url.path), [
        '/v1/inbox/read',
        '/v1/inbox/delete',
      ]);
      expect((jsonDecode(posts.first.body) as Map)['ids'], ['m1']);
      reading.feed = 'not json';
      expect(await client.inbox(), isNull);
      expect(Inbox.fromJson(null).messages, isEmpty);
      expect(inbox.messages.first.copyWith(read: true).read, isTrue);
    },
  );

  test('a card keeps its buttons, category, pin and expiry', () {
    final card = Inbox.fromJson({
      'messages': [
        {
          'id': 'm1',
          'title': 'Offer',
          'category': 'Offers',
          'pinned': true,
          'expiresAt': '2026-12-04T10:00:00Z',
          'buttons': [
            {'label': 'Pay', 'link': 'kudi://pay'},
            {'link': 'kudi://nameless'},
            {'label': 'Later'},
          ],
        },
      ],
    }).messages.single.copyWith(read: true);
    expect(card.buttons.map((b) => '${b.label} ${b.link}'), [
      'Pay kudi://pay',
      'Later null',
    ]);
    expect(
      [card.category, card.pinned, card.expiresAt?.toUtc().day],
      ['Offers', true, 4],
    );
  });

  test('a client that cannot read has no inbox', () async {
    final plain = await makeClient();
    expect(await plain.inbox(), isNull);
  });
}
