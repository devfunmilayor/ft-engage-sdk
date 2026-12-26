/// How one block of words is set in a message. Every part is optional; what is
/// left out keeps your app's own look.
class InAppFont {
  const InAppFont({
    this.family,
    this.weight,
    this.size,
    this.lineHeight,
    this.letterSpacing,
    this.italic = false,
  });

  /// `system`, `serif`, `mono`, or the name of a font your app already ships.
  /// A name the device does not have draws in your app's font.
  final String? family;

  /// 100 to 900 in steps of 100.
  final int? weight;

  /// Logical points at the normal text size; the person's text size setting
  /// still applies.
  final int? size;

  /// A multiple of the size.
  final double? lineHeight;
  final double? letterSpacing;
  final bool italic;

  static final _name = RegExp(r'^[A-Za-z0-9 _-]{1,48}$');

  /// Reads a `font` object, keeping only the parts that are valid.
  static InAppFont? parse(Object? raw) {
    if (raw is! Map) return null;
    double? number(String key, double min, double max) {
      final v = raw[key];
      return v is num && v >= min && v <= max ? v.toDouble() : null;
    }

    final family = raw['family'];
    final weight = raw['weight'];
    final font = InAppFont(
      family: family is String && _name.hasMatch(family) ? family : null,
      weight: weight is int && weight >= 100 && weight <= 900
          ? weight ~/ 100 * 100
          : null,
      size: number('size', 10, 48)?.round(),
      lineHeight: number('lineHeight', 0.9, 2.2),
      letterSpacing: number('letterSpacing', -1, 6),
      italic: raw['italic'] == true,
    );
    final empty =
        font.family == null &&
        font.weight == null &&
        font.size == null &&
        font.lineHeight == null &&
        font.letterSpacing == null &&
        !font.italic;
    return empty ? null : font;
  }
}
