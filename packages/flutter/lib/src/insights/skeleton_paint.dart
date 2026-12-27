import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

/// One area to hide: where it is, what it was and how round its corners are.
class MaskArea {
  const MaskArea(this.rect, this.kind, [this.radius = 8]);

  final Rect rect;
  final MaskKind kind;
  final double radius;
}

/// The colour around [area], read only from pixels outside every hidden area.
int _surface(
  ByteData pixels,
  int width,
  int height,
  Rect area,
  List<Rect> all,
) {
  final found = <int>[];
  void take(double x, double y) {
    final at = Offset(x, y);
    if (x < 0 || y < 0 || x >= width || y >= height) return;
    if (all.any((r) => r.contains(at))) return;
    final i = (y.floor() * width + x.floor()) * 4;
    found.add(
      pixels.getUint8(i) << 16 |
          pixels.getUint8(i + 1) << 8 |
          pixels.getUint8(i + 2),
    );
  }

  for (var n = 0; n <= 12; n++) {
    final x = area.left + area.width * n / 12;
    final y = area.top + area.height * n / 12;
    take(x, area.top - 3);
    take(x, area.bottom + 3);
    take(area.left - 3, y);
    take(area.right + 3, y);
  }
  if (found.isEmpty) return 0xF2F2F2;
  int median(int shift) {
    final values = [for (final c in found) c >> shift & 255]..sort();
    return values[values.length ~/ 2];
  }

  return median(16) << 16 | median(8) << 8 | median(0);
}

Paint _fill(int rgb) => Paint()..color = Color(0xFF000000 | rgb);

/// Covers every area with the colour around it, then draws a placeholder in
/// the shape of what was there. Nothing under an area survives. Returns the
/// shapes, in frame pixels, for replay.
List<MaskShape> paintSkeletons(
  Canvas canvas,
  List<MaskArea> areas, {
  required ByteData pixels,
  required int width,
  required int height,
  required double ratio,
}) {
  final covers = [
    for (final a in areas)
      Rect.fromLTRB(
        a.rect.left * ratio,
        a.rect.top * ratio,
        a.rect.right * ratio,
        a.rect.bottom * ratio,
      ).inflate(1),
  ];
  final surfaces = [
    for (final c in covers) _surface(pixels, width, height, c, covers),
  ];
  for (var i = 0; i < areas.length; i++) {
    canvas.drawRect(covers[i], _fill(surfaces[i])..isAntiAlias = false);
  }
  final shapes = <MaskShape>[];
  for (var i = 0; i < areas.length; i++) {
    final at = covers[i].deflate(1);
    final shape = maskShape(
      areas[i].kind,
      at.left,
      at.top,
      at.width,
      at.height,
      radius: areas[i].radius,
      scale: ratio,
    );
    _draw(canvas, shape, SkeletonInk(surfaces[i]), ratio);
    shapes.add(shape);
  }
  return shapes;
}

void _draw(Canvas canvas, MaskShape shape, SkeletonInk ink, double scale) {
  final box = Rect.fromLTWH(
    shape.x.toDouble(),
    shape.y.toDouble(),
    shape.width.toDouble(),
    shape.height.toDouble(),
  );
  RRect round(Rect r, double radius) =>
      RRect.fromRectAndRadius(r, Radius.circular(radius));
  void pill(double left, double top, double width, double height) =>
      canvas.drawRRect(
        round(Rect.fromLTWH(left, top, width, height), height / 2),
        _fill(ink.base),
      );
  final r = shape.r.toDouble();
  final bar = min(box.height * 0.3, 12 * scale);
  switch (shape.kind) {
    case MaskKind.field:
      canvas.drawRRect(round(box, r), _fill(ink.light));
      canvas.drawRRect(
        round(box.deflate(scale / 2), r),
        _fill(ink.line)
          ..style = PaintingStyle.stroke
          ..strokeWidth = scale,
      );
      pill(
        box.left + 12 * scale,
        box.center.dy - bar / 2,
        box.width * 0.4,
        bar,
      );
    case MaskKind.card:
      final group = box.width / 4.75;
      for (var i = 0; i < 4; i++) {
        pill(box.left + i * group * 1.25, box.top, group, box.height);
      }
    case MaskKind.keypad:
      canvas.drawRRect(round(box, r), _fill(ink.light));
      final cell = Size(box.width / 3, box.height / 4);
      final dot = min(cell.shortestSide * 0.25, 14 * scale);
      for (var i = 0; i < 12; i++) {
        canvas.drawCircle(
          box.topLeft +
              Offset((i % 3 + 0.5) * cell.width, (i ~/ 3 + 0.5) * cell.height),
          dot,
          _fill(ink.base),
        );
      }
    case MaskKind.surface:
    case MaskKind.image:
      canvas.drawRRect(round(box, r), _fill(ink.light));
      if (box.height >= 56 * scale) {
        pill(
          box.left + box.width * 0.2,
          box.center.dy - bar,
          box.width * 0.6,
          bar * 0.8,
        );
        pill(
          box.left + box.width * 0.3,
          box.center.dy + bar * 0.4,
          box.width * 0.4,
          bar * 0.8,
        );
      }
    case MaskKind.text:
    case MaskKind.amount:
      canvas.drawRRect(round(box, r), _fill(ink.base));
  }
  if (box.height >= 14 * scale && box.width >= 56 * scale) {
    _lock(
      canvas,
      Offset(box.right - 10 * scale, box.top + 7 * scale),
      scale,
      ink.mark,
    );
  }
}

/// A small lock, so a hidden value is never taken for something loading.
void _lock(Canvas canvas, Offset at, double scale, int rgb) {
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: at + Offset(0, 1.5 * scale),
        width: 7 * scale,
        height: 5.5 * scale,
      ),
      Radius.circular(scale),
    ),
    _fill(rgb),
  );
  canvas.drawArc(
    Rect.fromCircle(center: at - Offset(0, 1.2 * scale), radius: 2.2 * scale),
    pi,
    pi,
    false,
    _fill(rgb)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2 * scale,
  );
}
