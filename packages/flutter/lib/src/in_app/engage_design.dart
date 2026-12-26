import 'package:flutter/painting.dart';

/// Your app's colours for one mode, for [EngageDesign.light] and
/// [EngageDesign.dark].
class EngageDesignColors {
  const EngageDesignColors({
    this.primary,
    this.onPrimary,
    this.surface,
    this.onSurface,
    this.muted,
    this.outline,
  });

  final Color? primary;
  final Color? onPrimary;
  final Color? surface;
  final Color? onSurface;
  final Color? muted;
  final Color? outline;
}

/// Tells messages designed to match your app what your `Theme` does not.
///
/// ```dart
/// EngageInApp(
///   engage: engage,
///   design: const EngageDesign(primary: Color(0xFF0B7A5A), radius: 12),
///   child: child!,
/// )
/// ```
///
/// Colours given here apply in light and dark mode; [light] and [dark]
/// replace them for one mode. A colour set on the campaign still wins.
/// Messages saved without "match the app" are not affected.
class EngageDesign {
  const EngageDesign({
    this.primary,
    this.onPrimary,
    this.surface,
    this.onSurface,
    this.muted,
    this.outline,
    this.light,
    this.dark,
    this.radius,
    this.buttonRadius,
    this.buttonHeight,
    this.font,
    this.headingFont,
    this.baseSize,
    this.space,
  });

  final Color? primary;
  final Color? onPrimary;
  final Color? surface;
  final Color? onSurface;
  final Color? muted;
  final Color? outline;
  final EngageDesignColors? light;
  final EngageDesignColors? dark;

  /// Corner radius of the message.
  final double? radius;
  final double? buttonRadius;
  final double? buttonHeight;

  /// A font family your app ships.
  final String? font;
  final String? headingFont;

  /// The size of your body text.
  final double? baseSize;

  /// The spacing unit, 8 by default.
  final double? space;
}
