import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_flutter/src/insights/screen_reader.dart';

const _people = ['chinedu okafor', 'Ifeanyi', 'Folasade'];

void main() {
  testWidgets('words in list and table rows are counted, never read', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(title: const Text('Send Money')),
          body: Column(
            children: [
              const Text('Recent'),
              ListTile(
                title: Text(_people[0]),
                subtitle: const Text('transfer to mum'),
                onTap: () {},
              ),
              DataTable(
                columns: const [DataColumn(label: Text('Payee'))],
                rows: [
                  DataRow(cells: [DataCell(Text(_people[1]))]),
                ],
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: 1,
                  itemBuilder: (_, _) => Row(
                    children: [
                      Text(_people[2]),
                      TextButton(onPressed: () {}, child: Text(_people[2])),
                    ],
                  ),
                ),
              ),
              TextButton(onPressed: () {}, child: const Text('Continue')),
            ],
          ),
        ),
      ),
    );
    final props = readScreen(strict: true).toProps();
    expect(props['title'], 'Send Money');
    expect(props['texts'], 'Recent');
    expect(props['buttons'], 'Continue');
    expect(props['list_items'], 1);
    final standard = readScreen().toProps();
    expect(standard['buttons'], contains(_people[0]));
    expect(standard['texts'], contains(_people[1]));
    expect(standard['buttons'], contains(_people[2]));
  });
}
