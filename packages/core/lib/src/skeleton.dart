import 'dart:math';

/// What a hidden area was, so replay can draw a placeholder of its shape.
enum MaskKind {
  text('text'),
  amount('amount'),
  field('field'),
  card('card'),
  keypad('keypad'),
  surface('surface'),
  image('image');

  const MaskKind(this.wire);

  final String wire;
}

/// The placeholder drawn over one hidden area, in frame pixels. It carries no
/// text and no length: hidden text and amounts get a fixed width.
class MaskShape {
  const MaskShape(this.kind, this.x, this.y, this.width, this.height, this.r);

  final MaskKind kind;
  final int x;
  final int y;
  final int width;
  final int height;
  final int r;

  Map<String, Object?> toJson() => {
    'k': kind.wire,
    'x': x,
    'y': y,
    'w': width,
    'h': height,
    'r': r,
  };
}

/// The placeholder for an area at [left], [top] of [width] by [height] frame
/// pixels, where [scale] is frame pixels for each logical pixel.
MaskShape maskShape(
  MaskKind kind,
  double left,
  double top,
  double width,
  double height, {
  double radius = 0,
  double scale = 1,
}) {
  var x = left, y = top, w = width, h = height, r = radius * scale;
  if (kind == MaskKind.text || kind == MaskKind.amount) {
    h = min(height, max(8 * scale, min(18 * scale, height * 0.62)));
    y = top + (height - h) / 2;
    if (kind == MaskKind.amount) {
      w = min(width, (height < 28 * scale ? 72 : 128) * scale);
      r = min(6 * scale, h / 2);
    } else {
      w = min(width, 80 * scale);
      r = h / 2;
    }
  }
  final px = max(0, x.round());
  final py = max(0, y.round());
  return MaskShape(
    kind,
    px,
    py,
    max(1, w.round()),
    max(1, h.round()),
    max(0, min(r, min(w, h) / 2).round()),
  );
}

/// The colours of a placeholder over a surface, as 0xRRGGBB.
class SkeletonInk {
  SkeletonInk(int surface)
    : base = _mix(surface, _dark(surface), _dark(surface) == 0 ? 0.11 : 0.13),
      light = _mix(surface, _dark(surface), _dark(surface) == 0 ? 0.04 : 0.24),
      line = _mix(surface, _dark(surface), _dark(surface) == 0 ? 0.16 : 0.20),
      mark = _mix(surface, _dark(surface), _dark(surface) == 0 ? 0.42 : 0.50);

  final int base;
  final int light;
  final int line;
  final int mark;

  /// The ink the surface is mixed with: white on a dark surface, else black.
  static int _dark(int rgb) {
    double channel(int v) {
      final s = v / 255;
      return s <= 0.04045
          ? s / 12.92
          : pow((s + 0.055) / 1.055, 2.4).toDouble();
    }

    final luminance =
        0.2126 * channel(rgb >> 16 & 255) +
        0.7152 * channel(rgb >> 8 & 255) +
        0.0722 * channel(rgb & 255);
    return luminance < 0.35 ? 0xFFFFFF : 0;
  }

  static int _mix(int a, int b, double t) {
    var out = 0;
    for (final shift in const [16, 8, 0]) {
      final from = a >> shift & 255;
      final to = b >> shift & 255;
      out |= (from + (to - from) * t).round() << shift;
    }
    return out;
  }
}

final _amounts = RegExp(
  r'(?:[₦$€£¥₵]|\b(?:NGN|USD|EUR|GBP|GHS|KES|ZAR|CAD)\b)\s?-?\d[\d,]*(?:\.\d+)?(?:\s?[kKmMbB]\b)?'
  r'|(?<![\d.,])\d[\d,]*(?:\.\d+)?\s?(?:NGN|USD|EUR|GBP|GHS|KES|ZAR|CAD)\b'
  r'|(?<![\d.,])\d{1,3}(?:,\d{3})+(?:\.\d+)?(?![\d,])'
  r'|(?<![\d.,/:-])\d+\.\d{2}(?![\d./])',
);
final _amountLabel = RegExp(
  r'\b(?:amount|balance|salary|income)\b',
  caseSensitive: false,
);

/// The amounts of money in [text], as start and end offsets.
List<(int, int)> amountSpans(String text) => [
  for (final m in _amounts.allMatches(text)) (m.start, m.end),
];

/// Whether a field with these words holds money.
bool amountLabel(String label) => _amountLabel.hasMatch(label);
