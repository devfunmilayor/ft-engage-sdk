import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'colors.dart';

class ArtPainter extends CustomPainter {
  ArtPainter(this.step, this.c, this.seconds);

  final String step;
  final MessengerColors c;
  final double seconds;

  void _pop(Canvas canvas, double delay, Offset centre, VoidCallback draw) {
    final t = ((seconds - delay) / 0.5).clamp(0.0, 1.0);
    if (t == 0) return;
    final scale = 0.6 + 0.4 * Curves.easeOutBack.transform(t);
    canvas.save();
    canvas.translate(centre.dx, centre.dy + 8 * (1 - t));
    canvas.scale(scale);
    canvas.translate(-centre.dx, -centre.dy);
    draw();
    canvas.restore();
  }

  void _box(Canvas canvas, Rect r, double radius, Color color) =>
      canvas.drawRRect(
        RRect.fromRectAndRadius(r, Radius.circular(radius)),
        Paint()..color = color,
      );

  void _icon(
    Canvas canvas,
    IconData icon,
    Offset at,
    double size,
    Color color,
  ) {
    final text = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontSize: size,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    text.paint(canvas, at - Offset(text.width / 2, text.height / 2));
    text.dispose();
  }

  void _dot(Canvas canvas, Offset at, double r, Color color) =>
      canvas.drawCircle(at, r, Paint()..color = color);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate((size.width - 320) / 2, 0);
    final line = c.muted.withValues(alpha: 0.4);
    final wiggle = seconds < 2 ? math.sin(seconds * 18) * 0.2 : 0.0;
    void cards(List<Rect> rects, void Function(int, Rect) inside) {
      for (final (i, r) in rects.indexed) {
        _pop(canvas, 0.2 + i * 0.3, r.center, () {
          _box(canvas, r, 10, c.bg);
          inside(i, r);
        });
      }
    }

    switch (step) {
      case 'welcome':
        _pop(canvas, 0.2, const Offset(109, 35), () {
          _box(canvas, const Rect.fromLTWH(24, 18, 170, 34), 12, c.bg);
          _box(canvas, const Rect.fromLTWH(38, 31, 120, 8), 4, line);
        });
        _pop(canvas, 0.9, const Offset(212, 79), () {
          _box(canvas, const Rect.fromLTWH(128, 62, 168, 34), 12, c.accent);
          _box(
            canvas,
            const Rect.fromLTWH(142, 75, 110, 8),
            4,
            c.onAccent.withValues(alpha: 0.75),
          );
        });
      case 'history':
        _box(canvas, const Rect.fromLTWH(40, 24, 240, 30), 10, c.bg);
        _icon(canvas, Icons.search_rounded, const Offset(58, 39), 18, c.accent);
        _pop(canvas, 0.5, const Offset(109, 39), () {
          _box(canvas, const Rect.fromLTWH(74, 35, 70, 8), 4, c.accent);
        });
        for (var i = 0; i < 2; i++) {
          final y = 66.0 + i * 22;
          _pop(canvas, 1 + i * 0.3, Offset(150, y + 6), () {
            _dot(canvas, Offset(56, y + 6), 9, c.accent.withValues(alpha: 0.4));
            _box(canvas, Rect.fromLTWH(74, y + 2, 180.0 - i * 50, 8), 4, line);
          });
        }
      case 'newChat':
        cards(
          [for (var i = 0; i < 3; i++) Rect.fromLTWH(60, 14 + i * 32, 200, 26)],
          (_, r) {
            _dot(canvas, Offset(76, r.center.dy), 7, c.accent);
            _box(canvas, Rect.fromLTWH(92, r.center.dy - 4, 110, 8), 4, line);
          },
        );
      case 'composer':
        const icons = [
          Icons.image_outlined,
          Icons.description_outlined,
          Icons.mic_none_rounded,
          Icons.sentiment_satisfied_alt_rounded,
        ];
        cards([
          for (var i = 0; i < 4; i++) Rect.fromLTWH(44 + i * 64, 36, 46, 46),
        ], (i, r) => _icon(canvas, icons[i], r.center, 24, c.accent));
      case 'callButton' || 'calls':
        _dot(
          canvas,
          const Offset(160, 59),
          46,
          c.accent.withValues(alpha: .18),
        );
        _dot(canvas, const Offset(160, 59), 30, c.accent);
        canvas.save();
        canvas.translate(160, 59);
        canvas.rotate(wiggle);
        _icon(canvas, Icons.call_outlined, Offset.zero, 26, c.onAccent);
        canvas.restore();
      case 'share':
        _pop(canvas, 0, const Offset(160, 60), () {
          _box(canvas, const Rect.fromLTWH(118, 10, 84, 100), 12, c.bg);
          _box(canvas, const Rect.fromLTWH(128, 24, 64, 12), 4, c.accent);
          _box(canvas, const Rect.fromLTWH(128, 49, 56, 8), 4, line);
          _box(canvas, const Rect.fromLTWH(128, 71, 40, 8), 4, line);
        });
        _pop(canvas, 0.7, const Offset(186, 96), () {
          canvas.drawCircle(
            const Offset(186, 96),
            16,
            Paint()
              ..color = c.accent
              ..style = PaintingStyle.stroke
              ..strokeWidth = 4,
          );
        });
      case 'updates':
        canvas.save();
        canvas.translate(160, 58);
        canvas.rotate(wiggle);
        _icon(
          canvas,
          Icons.notifications_none_rounded,
          Offset.zero,
          68,
          c.accent,
        );
        canvas.restore();
        _pop(canvas, 0.6, const Offset(182, 32), () {
          _dot(canvas, const Offset(182, 32), 9, const Color(0xFFC8322B));
        });
      case 'help':
        cards(
          [for (var i = 0; i < 3; i++) Rect.fromLTWH(56 + i * 74, 28, 60, 70)],
          (_, r) {
            _box(canvas, Rect.fromLTWH(r.left + 10, 42, 40, 7), 3, c.accent);
            _box(canvas, Rect.fromLTWH(r.left + 10, 58, 34, 5), 2, line);
            _box(canvas, Rect.fromLTWH(r.left + 10, 70, 38, 5), 2, line);
          },
        );
      default:
        _pop(canvas, 0, const Offset(160, 59), () {
          _dot(canvas, const Offset(160, 59), 36, c.accent);
        });
        _pop(canvas, 0.4, const Offset(161, 59), () {
          _icon(
            canvas,
            Icons.check_rounded,
            const Offset(160, 59),
            48,
            c.onAccent,
          );
        });
    }
  }

  @override
  bool shouldRepaint(ArtPainter old) =>
      old.seconds != seconds || old.step != step;
}
