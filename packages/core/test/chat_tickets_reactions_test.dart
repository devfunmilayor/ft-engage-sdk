import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

import 'messenger_support.dart';

Map<String, Object> _line([List<Object> reactions = const []]) => {
  'id': 'm1',
  'seq': 1,
  'kind': 'text',
  'author': 'agent',
  'body': 'Done.',
  'at': '2027-01-01T09:00:00.000Z',
  'reactions': reactions,
};

const _thumb = {'emoji': '👍', 'by': 'customer'};

void main() {
  late MessengerServer server;
  late FtEngageChat chat;
  late EngageMessengerData data;

  setUp(() async {
    server = MessengerServer();
    final (_, state) = server.replies['GET /v1/chat/state']!;
    final features = (state as Map)['features'] as Map;
    features['tickets'] = true;
    features['reactions'] = true;
    final (_, page) = server.replies['GET /v1/chat/messages']!;
    (page as Map)['messages'] = [_line()];
    server.replies['GET /v1/chat/tickets'] = (200, fixture('chattickets-page'));
    server.replies['GET /v1/chat/tickets/tkt_1'] = (
      200,
      fixture('chatticketitem-timeline'),
    );
    chat = await startChat(server, MemoryStore());
    await settle();
    data = EngageMessengerData(chat, jitter: () => Duration.zero);
    await data.start();
  });

  tearDown(() async {
    await data.dispose();
    await chat.dispose();
  });

  test('tickets are unknown until asked for and carry a timeline', () async {
    expect(data.snapshot.tickets, isNull);
    await data.loadTickets();
    expect(data.snapshot.tickets!.single.number, 12);
    final one = await data.ticket('tkt_1');
    expect(one!.timeline, hasLength(2));
    expect(await data.ticket('missing'), isNull);
  });

  test('a reaction is put, removed and put back when refused', () async {
    await chat.refresh();
    server.replies['PUT /v1/chat/messages/m1/reaction'] = (
      200,
      {
        'message': _line([_thumb]),
      },
    );
    server.replies['DELETE /v1/chat/messages/m1/reaction'] = (
      200,
      {'message': _line()},
    );
    expect(await chat.react('m1', '👍'), isTrue);
    expect(server.bodies['PUT /v1/chat/messages/m1/reaction'], {'emoji': '👍'});
    expect(chat.snapshot.messages.single.myReaction, '👍');
    expect(await chat.react('m1', null), isTrue);
    expect(chat.snapshot.messages.single.myReaction, isNull);
    server.replies['PUT /v1/chat/messages/m1/reaction'] = (
      403,
      {'error': 'reactions_off'},
    );
    expect(await chat.react('m1', '👍'), isFalse);
    expect(chat.snapshot.messages.single.myReaction, isNull);
    expect(await chat.react('missing', '👍'), isFalse);
  });

  test('a refresh reads reactions on messages already held', () async {
    await chat.refresh();
    final (_, page) = server.replies['GET /v1/chat/messages']!;
    (page as Map)['messages'] = [
      _line([
        {'emoji': '❤️', 'by': 'agent'},
      ]),
    ];
    await chat.refresh();
    expect(chat.snapshot.messages.single.reactions!.single.emoji, '❤️');
  });
}
