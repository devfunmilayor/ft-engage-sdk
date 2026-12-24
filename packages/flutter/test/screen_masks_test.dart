import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_flutter/src/insights/screen_masks.dart';

final _root = GlobalKey();

Widget _screen(List<Widget> children) => MaterialApp(
  home: RepaintBoundary(
    key: _root,
    child: Scaffold(body: Column(children: children)),
  ),
);

Widget _field(String key, String label, String value) => SizedBox(
  height: 60,
  child: TextField(
    key: Key(key),
    decoration: InputDecoration(labelText: label),
    controller: TextEditingController(text: value),
  ),
);

ScreenMasks _masks(WidgetTester tester) {
  final element = _root.currentContext! as Element;
  return sensitiveMasks(element.renderObject!, hints: fieldHints(element));
}

Rect _rect(WidgetTester tester, Finder finder) {
  final box = tester.renderObject<RenderBox>(finder);
  return MatrixUtils.transformRect(
    box.getTransformTo(_root.currentContext!.findRenderObject()),
    Offset.zero & box.size,
  );
}

bool _covers(ScreenMasks masks, Rect target) =>
    masks.rects.any((r) => r.overlaps(target.deflate(2)));

void main() {
  testWidgets('only the sensitive field is covered', (tester) async {
    await tester.pumpWidget(
      _screen([
        const Text('Balance ₦250,000.00', key: Key('balance')),
        _field('name', 'First name', 'Ada'),
        _field('bvn', 'BVN', '22345678901'),
      ]),
    );
    final masks = _masks(tester);
    expect(
      _covers(masks, _rect(tester, find.byKey(const Key('balance')))),
      isFalse,
    );
    expect(_covers(masks, _rect(tester, find.text('Ada'))), isFalse);
    expect(_covers(masks, _rect(tester, find.text('22345678901'))), isTrue);
  });

  testWidgets('only the sensitive characters of a line are covered', (
    tester,
  ) async {
    await tester.pumpWidget(
      _screen([
        const Align(
          alignment: Alignment.centerLeft,
          child: Text('Sent to ada@example.com', key: Key('line')),
        ),
      ]),
    );
    final line = _rect(tester, find.byKey(const Key('line')));
    final masks = _masks(tester);
    expect(masks.rects, hasLength(1));
    expect(masks.rects.single.left, greaterThan(line.left + 20));
  });

  testWidgets('a PIN screen is marked secret and its digit boxes covered', (
    tester,
  ) async {
    await tester.pumpWidget(
      _screen([
        const Text('Enter your PIN'),
        const Text('7', key: Key('digit')),
      ]),
    );
    final masks = _masks(tester);
    expect(masks.secret, isTrue);
    expect(
      _covers(masks, _rect(tester, find.byKey(const Key('digit')))),
      isTrue,
    );
  });
}
