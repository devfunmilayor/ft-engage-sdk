import '../in_app_design.dart';
import 'color.dart';
import 'env.dart';
import 'look.dart';

const _light = (0xFFFFFFFF, 0xFF14161C);
const _dark = (0xFF16181D, 0xFFF2F3F5);
const _primary = 0xFF5B5BF6;
const _onPrimary = 0xFFFFFFFF;

bool _isDark(int c) =>
    contrastRatio(c, 0xFF000000) < contrastRatio(c, 0xFFFFFFFF);

(EngageColors, bool) resolveColors(InAppDesign design, EngageLookEnv env) {
  final base = env.dark ? _dark : _light;
  final forced = env.forcedColors;
  final s = design.style;
  final d = env.dark ? s.dark : null;
  final surfacePair = d?.background != null;
  final brandPair = d?.accent != null;
  final askSurface = forced
      ? null
      : (surfacePair ? d!.background : s.background);
  final askText = forced ? null : (surfacePair ? d!.text : s.text);
  final askAccent = forced ? null : (brandPair ? d!.accent : s.accent);
  final askOnAccent = forced
      ? null
      : (brandPair ? d!.buttonText : s.buttonText);
  final layers = forced
      ? [env.system]
      : [env.dark ? env.mappedDark : env.mappedLight, env.auto];
  int? first(int? Function(EngageScheme) pick) =>
      layers.map(pick).whereType<int>().firstOrNull;

  final surface = askSurface ?? first((x) => x.surface) ?? base.$1;
  var onSurface = askText ?? first((x) => x.onSurface) ?? base.$2;
  final custom = askSurface != null || askText != null;
  var muted =
      (custom ? null : first((x) => x.onSurfaceMuted)) ??
      mixColors(surface, onSurface, 85, 100);
  final outline =
      (custom ? null : first((x) => x.outline)) ??
      mixColors(surface, onSurface, _isDark(surface) ? 18 : 16, 100);
  final primary = askAccent ?? first((x) => x.primary) ?? _primary;
  var onPrimary = askOnAccent ?? first((x) => x.onPrimary) ?? _onPrimary;

  final text = env.highContrast ? 7.0 : 4.5;
  final ui = env.highContrast ? 4.5 : 3.0;
  var accentText = primary;
  if (!forced) {
    onSurface = ensureContrast(onSurface, surface, text);
    muted = ensureContrast(muted, surface, text);
    onPrimary = ensureContrast(onPrimary, primary, text);
    accentText = ensureContrast(primary, surface, text);
  }
  return (
    EngageColors(
      surface: surface,
      onSurface: onSurface,
      muted: muted,
      outline: outline,
      primary: primary,
      onPrimary: onPrimary,
      accentText: accentText,
    ),
    contrastRatio(primary, surface) < ui,
  );
}
