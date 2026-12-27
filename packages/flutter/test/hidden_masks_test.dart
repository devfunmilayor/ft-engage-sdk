import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_flutter/src/insights/screen_masks.dart';

final _root = GlobalKey();

Widget _app(Widget home) => MaterialApp(
  builder: (context, child) => RepaintBoundary(key: _root, child: child),
  home: home,
);

ScreenMasks _masks() {
  final element = _root.currentContext! as Element;
  return sensitiveMasks(
    element.renderObject!,
    elements: element,
    hints: fieldHints(element),
  );
}

Widget _password() => const Scaffold(
  body: Column(
    children: [Text('BVN 22345678901'), TextField(obscureText: true)],
  ),
);

const _plain = Scaffold(body: Text('Nothing to hide here'));

void main() {
  testWidgets('a covered route leaves no mask on the page above', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_password()));
    Navigator.of(
      tester.element(find.byType(TextField)),
    ).push(MaterialPageRoute<void>(builder: (_) => _plain));
    await tester.pumpAndSettle();
    expect(_masks().rects, isEmpty);
  });

  testWidgets(
    'hidden tabs, offstage, invisible and kept alive are not masked',
    (tester) async {
      for (final hidden in <Widget>[
        IndexedStack(index: 1, children: [_password(), _plain]),
        Stack(
          children: [
            Offstage(child: _password()),
            _plain,
          ],
        ),
        Stack(
          children: [
            Opacity(opacity: 0, child: _password()),
            _plain,
          ],
        ),
        Stack(
          children: [
            Visibility(visible: false, maintainState: true, child: _password()),
            _plain,
          ],
        ),
      ]) {
        await tester.pumpWidget(_app(hidden));
        await tester.pump();
        expect(_masks().rects, isEmpty, reason: '$hidden');
      }
      final scroll = ScrollController();
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: ListView.builder(
              controller: scroll,
              itemCount: 60,
              itemBuilder: (_, i) =>
                  i == 0 ? const _Kept() : const SizedBox(height: 100),
            ),
          ),
        ),
      );
      scroll.jumpTo(3000);
      await tester.pumpAndSettle();
      expect(_masks().rects, isEmpty);
    },
  );

  testWidgets('a field scrolled under a bar paints nothing on the bar', (
    tester,
  ) async {
    final scroll = ScrollController();
    await tester.pumpWidget(
      _app(
        Scaffold(
          appBar: AppBar(title: const Text('Account')),
          body: ListView(
            controller: scroll,
            children: const [
              TextField(obscureText: true),
              SizedBox(height: 2000),
            ],
          ),
        ),
      ),
    );
    scroll.jumpTo(30);
    await tester.pumpAndSettle();
    final bar = tester.getRect(find.byType(AppBar));
    expect(_masks().rects.where((r) => r.top < bar.bottom - 2), isEmpty);
  });

  testWidgets('on a PIN screen only boxes that show digits are covered', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Column(
            children: [
              const Text('Enter your PIN'),
              TextButton(onPressed: () {}, child: const Text('12')),
              const Text('7'),
            ],
          ),
        ),
      ),
    );
    final rects = _masks().rects;
    expect(rects, hasLength(1));
    expect(rects.single.center, tester.getRect(find.text('7')).center);
  });
}

class _Kept extends StatefulWidget {
  const _Kept();

  @override
  State<_Kept> createState() => _KeptState();
}

class _KeptState extends State<_Kept> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return const SizedBox(height: 100, child: Text('BVN 22345678901'));
  }
}
