import 'dart:math';

double _channel(int v) {
  final s = v / 255;
  return s <= 0.04045 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4).toDouble();
}

double luminance(int c) =>
    0.2126 * _channel(c >> 16 & 0xFF) +
    0.7152 * _channel(c >> 8 & 0xFF) +
    0.0722 * _channel(c & 0xFF);

double contrastRatio(int a, int b) {
  final x = luminance(a), y = luminance(b);
  return (max(x, y) + 0.05) / (min(x, y) + 0.05);
}

int mixColors(int from, int to, int k, int steps) {
  int mix(int shift) =>
      ((from >> shift & 0xFF) * (steps - k) +
          (to >> shift & 0xFF) * k +
          steps ~/ 2) ~/
      steps;
  return 0xFF000000 | mix(16) << 16 | mix(8) << 8 | mix(0);
}

int ensureContrast(int fg, int bg, double min) {
  if (contrastRatio(fg, bg) >= min) return 0xFF000000 | fg;
  const black = 0xFF000000, white = 0xFFFFFFFF;
  final pole = contrastRatio(black, bg) >= contrastRatio(white, bg)
      ? black
      : white;
  for (var k = 1; k <= 16; k++) {
    final c = mixColors(fg, pole, k, 16);
    if (contrastRatio(c, bg) >= min) return c;
  }
  return pole;
}

int? parseHexColor(Object? raw) {
  if (raw is! String || !RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(raw)) {
    return null;
  }
  return 0xFF000000 | int.parse(raw.substring(1), radix: 16);
}

String hexColor(int c) =>
    '#${(c & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
