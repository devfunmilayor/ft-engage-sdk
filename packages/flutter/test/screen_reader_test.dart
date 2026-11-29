import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_flutter/ft_engage_flutter.dart';

final _form = GlobalKey<FormState>();

Widget _topUp({bool covered = false}) => MaterialApp(
  home: Builder(
    builder: (context) => Scaffold(
      appBar: AppBar(title: const Text('Top up')),
      body: Column(
        children: [
          const Text('Wallet balance ₦12,500.00'),
          const Text('Choose an amount'),
          const EngageSensitive(child: Text('Card ending 4821')),
          const Offstage(child: Text('Hidden promo')),
          Form(
            key: _form,
            child: TextFormField(
              decoration: const InputDecoration(labelText: 'Amount'),
              validator: (v) => (v ?? '').isEmpty ? 'Enter an amount' : null,
            ),
          ),
          ElevatedButton(onPressed: () {}, child: const Text('Continue')),
          IconButton(
            onPressed: () {},
            tooltip: 'Help',
            icon: const Icon(Icons.help),
          ),
          Text(
            'Payment failed',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
      ),
    ),
  ),
);

void main() {
  testWidgets(
    'reads the title, words, buttons and fields, and skips hidden and sensitive parts',
    (tester) async {
      await tester.pumpWidget(_topUp());
      final d = readScreen();
      expect(d.title, 'Top up');
      expect(d.texts, [
        'Wallet balance ₦•••',
        'Choose an amount',
        'Payment failed',
      ]);
      expect(d.buttons, ['Continue', 'Help']);
      expect(d.fields.single.label, 'Amount');
      expect(d.fields.single.filled, isFalse);
      expect(d.errors.map((e) => '${e.where}: ${e.message}'), [
        'inline: Payment failed',
      ]);
      expect(d.toProps().toString(), isNot(contains('4821')));
      expect(d.toProps().toString(), isNot(contains('Hidden promo')));
    },
  );

  testWidgets('picks up field errors, filled fields and error dialogs', (
    tester,
  ) async {
    await tester.pumpWidget(_topUp());
    _form.currentState!.validate();
    await tester.pump();
    var d = readScreen();
    expect(
      d.errors.map((e) => '${e.where}: ${e.field}: ${e.message}'),
      contains('field: Amount: Enter an amount'),
    );
    expect(d.fields.single.error, 'Enter an amount');

    await tester.enterText(find.byType(TextFormField), '5000');
    expect(readScreen().fields.single.filled, isTrue);

    showDialog<void>(
      context: tester.element(find.text('Choose an amount')),
      builder: (_) => const AlertDialog(
        title: Text('Transfer declined'),
        content: Text('Insufficient funds. Try again later.'),
      ),
    );
    await tester.pumpAndSettle();
    d = readScreen();
    expect(d.dialog, 'Transfer declined');
    expect(d.errors.map((e) => e.where), contains('dialog'));
  });

  testWidgets('a screen covered by another route is not read', (tester) async {
    await tester.pumpWidget(_topUp());
    Navigator.of(tester.element(find.text('Choose an amount'))).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Receipt')),
          body: const Text('Done'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final d = readScreen();
    expect(d.title, 'Receipt');
    expect(d.texts, ['Done']);
  });
}
