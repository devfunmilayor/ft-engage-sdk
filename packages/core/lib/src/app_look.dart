import 'adapt/color.dart';

/// The colour roles an app look may carry. Anything else is left out.
const _roles = [
  'primary',
  'onPrimary',
  'surface',
  'onSurface',
  'onSurfaceMuted',
  'outline',
  'error',
];

final _family = RegExp(r'^[A-Za-z0-9 _-]{1,64}$');
final _version = RegExp(r'^[A-Za-z0-9._+-]{1,32}$');

/// The brand-level colours, type and shape of one app, sent so the console can
/// preview messages in them. It has no field for anything about the person,
/// their settings, their device's size or what is on screen.
class EngageAppLook {
  const EngageAppLook({
    required this.platform,
    required this.sdk,
    required this.release,
    this.light,
    this.dark,
    this.family,
    this.headingFamily,
    this.baseSize,
    this.card,
    this.button,
    this.buttonHeight,
    this.sources = const {},
  });

  /// `ios`, `android` or `web`.
  final String platform;
  final String sdk;

  /// False for a debug or profile build, which never replaces a release look.
  final bool release;

  /// Colours by role, as `0xAARRGGBB`.
  final Map<String, int>? light;
  final Map<String, int>? dark;
  final String? family;
  final String? headingFamily;
  final num? baseSize;
  final num? card;
  final num? button;
  final num? buttonHeight;

  /// Where each value came from: `auto`, `mapped` or `default`.
  final Map<String, String> sources;

  static Map<String, String>? _scheme(Map<String, int>? colors) {
    final out = {
      for (final role in _roles)
        if (colors?[role] != null) role: hexColor(colors![role]!),
    };
    return out.isEmpty ? null : out;
  }

  static String? _name(String? v) =>
      v != null && _family.hasMatch(v) ? v : null;

  /// The body of `POST /v1/app-look`. [light] and [dark] replace this look's
  /// schemes, so the last one seen of each mode can go together. Null when
  /// there is no colour to report.
  Map<String, Object?>? toJson({
    required String installId,
    required String sdkVersion,
    String? appVersion,
    Map<String, int>? light,
    Map<String, int>? dark,
  }) {
    final l = _scheme(light ?? this.light), d = _scheme(dark ?? this.dark);
    if (l == null && d == null) return null;
    final body = _name(family), heading = _name(headingFamily);
    final type = {
      'family': ?body,
      'headingFamily': ?heading,
      'baseSize': ?baseSize?.clamp(8, 32),
    };
    final shape = {
      'card': ?card?.clamp(0, 64),
      'button': ?button?.clamp(0, 64),
    };
    return {
      'v': 1,
      'installId': installId,
      'platform': platform,
      'sdk': sdk,
      'sdkVersion': sdkVersion,
      if (appVersion != null && _version.hasMatch(appVersion))
        'appVersion': appVersion,
      'build': release ? 'release' : 'debug',
      'schemes': {'light': l, 'dark': d},
      if (type.isNotEmpty) 'type': type,
      if (shape.isNotEmpty) 'shape': shape,
      if (buttonHeight != null)
        'button': {'height': buttonHeight!.clamp(24, 96)},
      if (sources.isNotEmpty) 'sources': sources,
    };
  }
}
