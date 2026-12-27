import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  Future<List<Object?>> sent(ScriptedTransport transport) async => [
    for (final call in transport.to('/v1/events'))
      for (final e in call.json['events'] as List<dynamic>)
        [(e as Map)['name'], e['props']],
  ];

  test('an arrival and a tap are each reported once per send', () async {
    final transport = ScriptedTransport();
    final client = await makeClient(transport: transport);
    await client.pushReceived({'stepId': 'send-1'});
    await client.pushReceived({'stepId': 'send-1'});
    await client.pushOpened({'stepId': 'send-1'});
    await client.track('push.opened', props: {'send': 'send-1'});
    await client.pushOpened({'stepId': 'send-2'});
    await client.flush();
    expect(await sent(transport), [
      [
        'push.received',
        {'send': 'send-1'},
      ],
      [
        'push.opened',
        {'send': 'send-1'},
      ],
      [
        'push.opened',
        {'send': 'send-2'},
      ],
    ]);
  });

  test('a button tap is still reported after the plain tap', () async {
    final transport = ScriptedTransport();
    final client = await makeClient(transport: transport);
    await client.pushOpened({'stepId': 'send-1'});
    await client.track(
      'push.opened',
      props: {'send': 'send-1', 'button': 'b1'},
    );
    await client.flush();
    expect(await sent(transport), hasLength(2));
  });

  test('other senders, silent checks and chat replies are ignored', () async {
    final client = await makeClient();
    await client.pushReceived({'title': 'x'});
    await client.pushReceived({'stepId': 'send-1', 'probe': '1'});
    await client.pushOpened({'stepId': 'chat:1', 'ftengage_type': 'chat'});
    await client.pushOpened({'stepId': 7});
    expect(client.pendingCount, 0);
  });

  test('a report refused for consent can be made again', () async {
    final client = await makeClient(requireConsent: true);
    await client.pushOpened({'stepId': 'send-1'});
    expect(client.pendingCount, 0);
    await client.setConsent(ConsentState.granted);
    await client.pushOpened({'stepId': 'send-1'});
    expect(client.pendingCount, 1);
  });
}
