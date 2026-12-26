import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

/// [base] set the way a message asked for, or [base] itself when it did not.
///
/// Sizes are logical points, so the person's text size setting still applies.
TextStyle? withBlockFont(TextStyle? base, InAppFont? font) {
  if (font == null) return base;
  final apple =
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;
  final (family, fallback) = switch (font.family) {
    null => (null, null),
    'system' => (apple ? 'CupertinoSystemText' : 'Roboto', null),
    'serif' => ('serif', const ['Times New Roman', 'Georgia', 'Noto Serif']),
    'mono' => ('monospace', const ['Menlo', 'Courier New', 'Courier']),
    final name => (name, null),
  };
  final weight = font.weight;
  return (base ?? const TextStyle()).copyWith(
    fontFamily: family,
    fontFamilyFallback: fallback,
    fontSize: font.size?.toDouble(),
    fontWeight: weight == null ? null : FontWeight.values[weight ~/ 100 - 1],
    fontVariations: weight == null
        ? null
        : [FontVariation('wght', weight.toDouble())],
    fontStyle: font.italic ? FontStyle.italic : null,
    height: font.lineHeight,
    letterSpacing: font.letterSpacing,
  );
}
