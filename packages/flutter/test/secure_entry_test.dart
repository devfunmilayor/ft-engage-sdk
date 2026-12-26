import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_flutter/ft_engage_flutter.dart';

import 'replay_test.dart' show Recording, app, named, start;

Widget _pad() => Column(
  children: [
    const Text('Enter your PIN'),
    for (final row in ['123', '456', '789', ' 0 '])
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          for (final k in row.split(''))
            SizedBox(
              width: 80,
              height: 60,
              child: k == ' '
                  ? null
                  : TextButton(onPressed: () {}, child: Text(k)),
            ),
        ],
      ),
    TextButton(onPressed: () {}, child: const Text('Back')),
  ],
);

void main() {
  testWidgets('a PIN pad sends the area once per entry, never a key', (
    tester,
  ) async {
    final (engage, transport) = await start(insights: const InsightsConfig());
    await tester.pumpWidget(
      app(engage, {'/': (_) => Scaffold(body: _pad())}),
    );
    await tester.pumpAndSettle();
    for (final k in ['1', '5', '9', '0']) {
      await tester.tap(find.text(k));
      await tester.pump(const Duration(milliseconds: 200));
    }
    await tester.tap(find.text('Back'));
    await tester.pump(const Duration(seconds: 3));
    await engage.replay!.buffer.flush();

    final events = transport.events();
    final zones = named(events, 'zonetap');
    expect(zones, hasLength(2));
    expect(zones.first['zone'], zones.last['zone']);
    expect(named(events, 'tap'), hasLength(1));
    final zone = (zones.first['zone'] as List).cast<int>();
    expect(zone[2], greaterThan(200));
    expect(zone[3], greaterThan(180));
    expect(transport, isA<Recording>());
  });
}
