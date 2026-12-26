import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:ft_engage_flutter/src/insights/frame_capture.dart';

final _boundary = GlobalKey();

Widget _screen(String secret, String mail, String amount) => MaterialApp(
  debugShowCheckedModeBanner: false,
  home: RepaintBoundary(
    key: _boundary,
    child: Scaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            obscureText: true,
            controller: TextEditingController(text: secret),
          ),
          Text('BVN $mail'),
          Text('Balance ₦$amount'),
        ],
      ),
    ),
  ),
);

Future<CapturedFrame> _take(WidgetTester tester, {bool show = false}) async {
  final context = _boundary.currentContext! as Element;
  CapturedFrame? frame;
  await tester.runAsync(() async {
    frame = await captureFrame(
      context.renderObject! as RenderRepaintBoundary,
      const FrameConfig(width: 400, maskBudget: Duration(seconds: 5)),
      elements: context,
      showAmounts: show,
    );
    await ui.instantiateImageCodec(Uint8List.fromList(frame!.bytes));
  });
  return frame!;
}

void main() {
  testWidgets('the frame does not depend on the hidden values', (tester) async {
    await tester.pumpWidget(_screen('1234', '22345678901', '250,000.00'));
    final one = await _take(tester);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      _screen('987654321012', '99999999999999', '9,875,000.55'),
    );
    final two = await _take(tester);
    expect(two.bytes, one.bytes);
    expect(
      [for (final m in two.masks) m.toJson()],
      [for (final m in one.masks) m.toJson()],
    );
    expect(one.masks.map((m) => m.kind), [
      MaskKind.text,
      MaskKind.amount,
      MaskKind.field,
    ]);
    final shown = await _take(tester, show: true);
    expect(shown.masks.map((m) => m.kind), [MaskKind.text, MaskKind.field]);
  });
}
