import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'engage_design.dart';
import 'in_app_card.dart' show InAppStyle;

/// What can be read from the app's own theme. Only values chosen for the
/// whole app: nothing on screen, and no setting of the person's.
class AppTheme {
  const AppTheme({
    required this.dark,
    this.colors = const EngageScheme(),
    this.shape = const EngageShape(),
    this.error,
  });

  final bool dark;
  final EngageScheme colors;
  final EngageShape shape;
  final int? error;
}

int? _argb(Color? color, [int? under]) {
  if (color == null) return null;
  final solid = color.a < 1 && under != null
      ? Color.alphaBlend(color, Color(under))
      : color;
  return solid.toARGB32() | 0xFF000000;
}

double? _radius(ShapeBorder? shape) {
  if (shape is StadiumBorder) return 64;
  if (shape is RoundedRectangleBorder) {
    return shape.borderRadius.resolve(TextDirection.ltr).topLeft.x;
  }
  return null;
}

/// The Material theme above [context], else the Cupertino one, else only the
/// system's light or dark.
AppTheme readAppTheme(BuildContext context) {
  if (context.findAncestorWidgetOfExactType<Theme>() != null) {
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    final surface = _argb(c.surface);
    final body = theme.textTheme.bodyMedium;
    final heading = theme.textTheme.titleLarge?.fontFamily;
    final button = theme.filledButtonTheme.style;
    final height =
        button?.minimumSize?.resolve(const {})?.height ??
        button?.fixedSize?.resolve(const {})?.height;
    return AppTheme(
      dark: theme.brightness == Brightness.dark,
      error: _argb(c.error, surface),
      colors: EngageScheme(
        surface: surface,
        onSurface: _argb(c.onSurface, surface),
        onSurfaceMuted: _argb(c.onSurfaceVariant, surface),
        outline: _argb(c.outlineVariant, surface),
        primary: _argb(c.primary, surface),
        onPrimary: _argb(c.onPrimary, _argb(c.primary, surface)),
      ),
      shape: EngageShape(
        card: _radius(theme.cardTheme.shape ?? theme.dialogTheme.shape),
        button: _radius(button?.shape?.resolve(const {})),
        buttonHeight: height != null && height.isFinite && height > 0
            ? height
            : null,
        font: body?.fontFamily,
        headingFont: heading == body?.fontFamily ? null : heading,
        baseSize: body?.fontSize,
      ),
    );
  }
  if (context.findAncestorWidgetOfExactType<CupertinoTheme>() == null) {
    return AppTheme(
      dark: MediaQuery.platformBrightnessOf(context) == Brightness.dark,
    );
  }
  final theme = CupertinoTheme.of(context);
  Color of(Color c) => CupertinoDynamicColor.resolve(c, context);
  final surface = _argb(of(theme.scaffoldBackgroundColor));
  final primary = _argb(of(theme.primaryColor), surface);
  final text = theme.textTheme.textStyle;
  return AppTheme(
    dark: CupertinoTheme.brightnessOf(context) == Brightness.dark,
    error: _argb(of(CupertinoColors.systemRed), surface),
    colors: EngageScheme(
      surface: surface,
      onSurface: _argb(text.color == null ? null : of(text.color!), surface),
      onSurfaceMuted: _argb(of(CupertinoColors.secondaryLabel), surface),
      outline: _argb(of(CupertinoColors.separator), surface),
      primary: primary,
      onPrimary: _argb(of(theme.primaryContrastingColor), primary),
    ),
    shape: EngageShape(font: text.fontFamily, baseSize: text.fontSize),
  );
}

/// What the developer declared for one mode: [design] first, then [style].
EngageScheme mappedScheme(
  EngageDesign? design,
  InAppStyle style, {
  required bool dark,
}) {
  final mode = dark ? design?.dark : design?.light;
  final surface = _argb(mode?.surface ?? design?.surface ?? style.background);
  final primary = _argb(
    mode?.primary ?? design?.primary ?? style.button,
    surface,
  );
  return EngageScheme(
    surface: surface,
    onSurface: _argb(
      mode?.onSurface ?? design?.onSurface ?? style.text,
      surface,
    ),
    onSurfaceMuted: _argb(mode?.muted ?? design?.muted ?? style.muted, surface),
    outline: _argb(mode?.outline ?? design?.outline, surface),
    primary: primary,
    onPrimary: _argb(
      mode?.onPrimary ?? design?.onPrimary ?? style.buttonText,
      primary,
    ),
  );
}

EngageShape mappedShape(EngageDesign? design, InAppStyle style) => EngageShape(
  card:
      design?.radius ??
      (style.radius == const InAppStyle().radius ? null : style.radius),
  button: design?.buttonRadius,
  buttonHeight: design?.buttonHeight,
  font: design?.font,
  headingFont: design?.headingFont,
  baseSize: design?.baseSize,
  space: design?.space,
);

/// The name of a font the app ships. System font aliases are left out.
String? _family(String? family) {
  final name = family?.split('/').last;
  if (name == null ||
      name.startsWith('.') ||
      name.startsWith('CupertinoSystem')) {
    return null;
  }
  return name;
}

/// The app look to report from [context], or null when there is nothing to
/// say. High contrast swaps the app's theme, so nothing is read while it is on:
/// the report must never tell which settings a person uses.
EngageAppLook? appLookOf(
  BuildContext context, {
  required String platform,
  required EngageDesign? design,
  required InAppStyle style,
}) {
  if (MediaQuery.highContrastOf(context)) return null;
  final app = readAppTheme(context);
  final mapped = mappedScheme(design, style, dark: app.dark);
  final declared = mappedShape(design, style);
  final sources = <String, String>{};
  T? pick<T extends Object>(String name, T? mine, T? auto) {
    final value = mine ?? auto;
    if (value != null) sources[name] = mine != null ? 'mapped' : 'auto';
    return value;
  }

  final a = app.colors;
  final primary = pick('primary', mapped.primary, a.primary);
  final onPrimary = pick('onPrimary', mapped.onPrimary, a.onPrimary);
  final surface = pick('surface', mapped.surface, a.surface);
  final onSurface = pick('onSurface', mapped.onSurface, a.onSurface);
  final muted = pick('onSurfaceMuted', mapped.onSurfaceMuted, a.onSurfaceMuted);
  final outline = pick('outline', mapped.outline, a.outline);
  final error = pick('error', null, app.error);
  final colors = {
    'primary': ?primary,
    'onPrimary': ?onPrimary,
    'surface': ?surface,
    'onSurface': ?onSurface,
    'onSurfaceMuted': ?muted,
    'outline': ?outline,
    'error': ?error,
  };
  if (colors.isEmpty) return null;
  return EngageAppLook(
    platform: platform,
    sdk: 'flutter',
    release: kReleaseMode,
    light: app.dark ? null : colors,
    dark: app.dark ? colors : null,
    family: pick('family', _family(declared.font), _family(app.shape.font)),
    headingFamily: pick(
      'headingFamily',
      _family(declared.headingFont),
      _family(app.shape.headingFont),
    ),
    baseSize: pick('baseSize', declared.baseSize, app.shape.baseSize),
    card: pick('card', declared.card, app.shape.card),
    button: pick('button', declared.button, app.shape.button),
    buttonHeight: pick('height', declared.buttonHeight, app.shape.buttonHeight),
    sources: sources,
  );
}

/// The look of an adaptive [design] on this screen. Null for a design saved
/// without `adapt`, or when the theme cannot be worked out: draw it as before.
(EngageLook, AppTheme)? adaptiveLook(
  BuildContext context,
  InAppDesign design,
  EngageDesign? mapped,
  InAppStyle style,
) {
  if (design.adapt != 1) return null;
  try {
    final app = readAppTheme(context);
    final size = MediaQuery.sizeOf(context);
    final look = resolveLook(
      design,
      EngageLookEnv(
        width: size.width,
        height: size.height,
        dark: app.dark,
        highContrast: MediaQuery.highContrastOf(context),
        reducedMotion: MediaQuery.disableAnimationsOf(context),
        rtl: Directionality.of(context) == TextDirection.rtl,
        textScale: MediaQuery.textScalerOf(context).scale(14) / 14,
        mappedLight: mappedScheme(mapped, style, dark: false),
        mappedDark: mappedScheme(mapped, style, dark: true),
        mapped: mappedShape(mapped, style),
        auto: app.colors,
        autoShape: app.shape,
      ),
    );
    return look == null ? null : (look, app);
  } on Object {
    return null;
  }
}
