import 'color.dart';

class EngageScheme {
  const EngageScheme({
    this.surface,
    this.onSurface,
    this.onSurfaceMuted,
    this.outline,
    this.primary,
    this.onPrimary,
  });

  factory EngageScheme.fromJson(Object? raw) {
    final j = raw is Map ? raw : const {};
    return EngageScheme(
      surface: parseHexColor(j['surface']),
      onSurface: parseHexColor(j['onSurface']),
      onSurfaceMuted: parseHexColor(j['onSurfaceMuted']),
      outline: parseHexColor(j['outline']),
      primary: parseHexColor(j['primary']),
      onPrimary: parseHexColor(j['onPrimary']),
    );
  }

  final int? surface;
  final int? onSurface;
  final int? onSurfaceMuted;
  final int? outline;
  final int? primary;
  final int? onPrimary;
}

class EngageShape {
  const EngageShape({
    this.card,
    this.button,
    this.buttonHeight,
    this.font,
    this.headingFont,
    this.baseSize,
    this.space,
  });

  factory EngageShape.fromJson(Object? raw) {
    final j = raw is Map ? raw : const {};
    num? n(String k) => j[k] is num ? j[k] as num : null;
    String? s(String k) => j[k] is String ? j[k] as String : null;
    return EngageShape(
      card: n('card'),
      button: n('button'),
      buttonHeight: n('buttonHeight'),
      font: s('font'),
      headingFont: s('headingFont'),
      baseSize: n('baseSize'),
      space: n('space'),
    );
  }

  final num? card;
  final num? button;
  final num? buttonHeight;
  final String? font;
  final String? headingFont;
  final num? baseSize;
  final num? space;
}

class EngageLookEnv {
  const EngageLookEnv({
    required this.width,
    required this.height,
    this.dark = false,
    this.highContrast = false,
    this.forcedColors = false,
    this.reducedMotion = false,
    this.rtl = false,
    this.textScale = 1,
    this.mappedLight = const EngageScheme(),
    this.mappedDark = const EngageScheme(),
    this.mapped = const EngageShape(),
    this.auto = const EngageScheme(),
    this.autoShape = const EngageShape(),
    this.system = const EngageScheme(),
  });

  factory EngageLookEnv.fromJson(Map<String, dynamic> j) {
    final mapped = j['mapped'] is Map ? j['mapped'] as Map : const {};
    final auto = j['auto'] is Map ? j['auto'] as Map : const {};
    return EngageLookEnv(
      width: j['width'] as num,
      height: j['height'] as num,
      dark: j['dark'] == true,
      highContrast: j['highContrast'] == true,
      forcedColors: j['forcedColors'] == true,
      reducedMotion: j['reducedMotion'] == true,
      rtl: j['rtl'] == true,
      textScale: j['textScale'] is num ? j['textScale'] as num : 1,
      mappedLight: EngageScheme.fromJson(mapped['light']),
      mappedDark: EngageScheme.fromJson(mapped['dark']),
      mapped: EngageShape.fromJson(mapped),
      auto: EngageScheme.fromJson(auto['colors']),
      autoShape: EngageShape.fromJson(auto),
      system: EngageScheme.fromJson(j['system']),
    );
  }

  final num width;
  final num height;
  final bool dark;
  final bool highContrast;
  final bool forcedColors;
  final bool reducedMotion;
  final bool rtl;
  final num textScale;
  final EngageScheme mappedLight;
  final EngageScheme mappedDark;
  final EngageShape mapped;
  final EngageScheme auto;
  final EngageShape autoShape;
  final EngageScheme system;
}
