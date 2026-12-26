import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_flutter/ft_engage_flutter.dart';
import 'package:ft_engage_flutter/src/insights/frame_capture.dart';

final _boundary = GlobalKey();

Widget signIn() => MaterialApp(
  debugShowCheckedModeBanner: false,
  home: RepaintBoundary(
    key: _boundary,
    child: Scaffold(
      backgroundColor: Colors.white,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(
            height: 40,
            child: Text('Welcome back', key: Key('plain')),
          ),
          SizedBox(
            key: const Key('password'),
            height: 60,
            child: TextField(
              obscureText: true,
              controller: TextEditingController(text: 'hunter2'),
            ),
          ),
          const SizedBox(
            height: 40,
            child: Text('Signed in as ada@example.com', key: Key('email')),
          ),
          const EngageSensitive(
            child: SizedBox(
              key: Key('card'),
              height: 60,
              child: ColoredBox(color: Colors.amber),
            ),
          ),
        ],
      ),
    ),
  ),
);

Rect _rectOf(WidgetTester tester, String key) {
  final box = tester.renderObject<RenderBox>(find.byKey(Key(key)));
  final root = _boundary.currentContext!.findRenderObject()!;
  return MatrixUtils.transformRect(
    box.getTransformTo(root),
    Offset.zero & box.size,
  );
}

bool _covers(List<Rect> masks, Rect target) =>
    masks.any((m) => m.inflate(1).contains(target.center));

void main() {
  testWidgets(
    'inputs, personal data and sensitive areas are covered; plain words are not',
    (tester) async {
      await tester.pumpWidget(signIn());
      final root = _boundary.currentContext!.findRenderObject()!;
      final masks = maskRects(root, PrivacyLevel.inputs);
      expect(_covers(masks, _rectOf(tester, 'password')), isTrue);
      expect(_covers(masks, _rectOf(tester, 'email')), isTrue);
      expect(_covers(masks, _rectOf(tester, 'card')), isTrue);
      expect(_covers(masks, _rectOf(tester, 'plain')), isFalse);
      final all = maskRects(root, PrivacyLevel.text);
      expect(_covers(all, _rectOf(tester, 'plain')), isTrue);
    },
  );

  testWidgets(
    'EngageVisible shows a country field, but never a password or personal data',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: RepaintBoundary(
            key: _boundary,
            child: Scaffold(
              body: Column(
                children: [
                  EngageVisible(
                    child: Column(
                      children: [
                        SizedBox(
                          key: const Key('country'),
                          height: 60,
                          child: TextField(
                            controller: TextEditingController(text: 'Nigeria'),
                          ),
                        ),
                        SizedBox(
                          key: const Key('secret'),
                          height: 60,
                          child: TextField(
                            obscureText: true,
                            controller: TextEditingController(text: 'hunter2'),
                          ),
                        ),
                        SizedBox(
                          key: const Key('mail'),
                          height: 60,
                          child: TextField(
                            controller: TextEditingController(
                              text: 'ada@example.com',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    key: const Key('other'),
                    height: 60,
                    child: TextField(
                      controller: TextEditingController(text: 'Lagos'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final root = _boundary.currentContext!.findRenderObject()!;
      final masks = maskRects(root, PrivacyLevel.inputs);
      expect(_covers(masks, _rectOf(tester, 'country')), isFalse);
      expect(_covers(masks, _rectOf(tester, 'secret')), isTrue);
      expect(_covers(masks, _rectOf(tester, 'mail')), isTrue);
      expect(_covers(masks, _rectOf(tester, 'other')), isTrue);
    },
  );

  testWidgets(
    'the picture that leaves the device is painted over where it must be',
    (tester) async {
      await tester.pumpWidget(signIn());
      final boundary =
          _boundary.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final card = _rectOf(tester, 'card');
      final plain = _rectOf(tester, 'plain');
      await tester.runAsync(() async {
        final frame = await captureFrame(
          boundary,
          const FrameConfig(width: 200, maskBudget: Duration(seconds: 5)),
        );
        expect(frame, isNotNull);
        expect(frame!.mime, 'image/png');
        expect(frame.width, 200);
        expect(frame.hash, matches(RegExp(r'^[0-9a-f]{16}$')));
        final codec = await ui.instantiateImageCodec(
          Uint8List.fromList(frame.bytes),
        );
        final image = (await codec.getNextFrame()).image;
        final pixels = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        final ratio = frame.width / boundary.size.width;
        int brightness(Offset p) {
          final x = (p.dx * ratio).round().clamp(0, image.width - 1);
          final y = (p.dy * ratio).round().clamp(0, image.height - 1);
          final i = (y * image.width + x) * 4;
          return pixels.getUint8(i) +
              pixels.getUint8(i + 1) +
              pixels.getUint8(i + 2);
        }

        expect(
          brightness(card.center),
          greaterThan(600),
          reason: 'the amber sensitive card is replaced by a placeholder',
        );
        expect(
          brightness(Offset(plain.right - 4, plain.center.dy)),
          greaterThan(600),
          reason: 'the white page stays',
        );
      });
    },
  );

  testWidgets('masking that fails drops the frame', (tester) async {
    await tester.pumpWidget(signIn());
    final boundary =
        _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final frame = await captureFrame(
        boundary,
        const FrameConfig(maskBudget: Duration.zero),
      );
      expect(frame, isNull);
    });
  });
}
