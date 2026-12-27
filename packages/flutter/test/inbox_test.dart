import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_flutter/ft_engage_flutter.dart';

void main() {
  testWidgets(
    'the inbox lists messages, marks one read when opened and removes one on swipe',
    (tester) async {
      final read = <String>[];
      final removed = <String>[];
      final opened = <String?>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EngageInbox(
              load: () async => const Inbox([
                InboxMessage(
                  id: 'm1',
                  title: 'Your card',
                  body: 'Order a free card',
                  read: false,
                  deepLink: 'kudi://cards',
                ),
                InboxMessage(id: 'm2', title: 'Welcome', body: '', read: true),
              ]),
              markRead: (ids) async {
                read.addAll(ids);
                return true;
              },
              remove: (ids) async {
                removed.addAll(ids);
                return true;
              },
              onOpen: (m) => opened.add(m.deepLink),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('inbox-unread-m1')), findsOneWidget);
      await tester.tap(find.byKey(const Key('inbox-message-m1')));
      await tester.pumpAndSettle();
      expect(
        [read, opened],
        [
          ['m1'],
          ['kudi://cards'],
        ],
      );
      expect(find.byKey(const Key('inbox-unread-m1')), findsNothing);
      await tester.tap(find.byKey(const Key('inbox-message-m1')));
      expect(read, ['m1'], reason: 'read once');
      await tester.drag(
        find.byKey(const Key('inbox-message-m2')),
        const Offset(-600, 0),
      );
      await tester.pumpAndSettle();
      expect(removed, ['m2']);
      expect(find.text('Welcome'), findsNothing);
    },
  );

  testWidgets('a card shows its parts, a button opens its own link and an '
      'expired one is gone', (tester) async {
    final opened = <String?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EngageInbox(
            load: () async => Inbox([
              InboxMessage(
                id: 'c1',
                title: 'Offer',
                body: 'Cashback today',
                read: false,
                deepLink: 'kudi://offers',
                category: 'Offers',
                pinned: true,
                expiresAt: DateTime.now().add(const Duration(days: 2)),
                buttons: const [
                  InboxButton(label: 'Pay now', link: 'kudi://pay'),
                  InboxButton(label: 'Later'),
                ],
              ),
              InboxMessage(
                id: 'c2',
                title: 'Old offer',
                body: '',
                read: true,
                expiresAt: DateTime(2020),
              ),
            ]),
            markRead: (_) async => true,
            remove: (_) async => true,
            onOpen: (m) => opened.add(m.deepLink),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Offers'), findsOneWidget);
    expect(
      tester.widget<Icon>(find.byIcon(Icons.push_pin)).semanticLabel,
      'Pinned',
    );
    expect(find.textContaining('Until '), findsOneWidget);
    expect(find.text('Old offer'), findsNothing);
    await tester.tap(find.text('Pay now'));
    await tester.tap(find.text('Later'));
    expect(opened, ['kudi://pay', 'kudi://offers']);
  });

  testWidgets('an empty inbox says so', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EngageInbox(
            load: () async => const Inbox([]),
            markRead: (_) async => true,
            remove: (_) async => true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No messages yet.'), findsOneWidget);
  });
}
