enum InAppAnimation { fade, slide, pop, none }

class InAppDarkColors {
  const InAppDarkColors({
    this.background,
    this.text,
    this.accent,
    this.buttonText,
  });
  final int? background;
  final int? text;
  final int? accent;
  final int? buttonText;
}

class InAppDesignStyle {
  const InAppDesignStyle({
    this.background,
    this.text,
    this.accent,
    this.buttonText,
    this.radius,
    this.overlay,
    this.dismissOnTapOutside = true,
    this.closeButton = true,
    this.animation = InAppAnimation.pop,
    this.dark,
  });
  final int? background;
  final int? text;
  final int? accent;
  final int? buttonText;
  final int? radius;
  final double? overlay;
  final bool dismissOnTapOutside;
  final bool closeButton;
  final InAppAnimation animation;
  final InAppDarkColors? dark;
}

int? _colour(Object? raw) {
  if (raw is! String || !RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(raw)) {
    return null;
  }
  return 0xFF000000 | int.parse(raw.substring(1), radix: 16);
}

InAppDarkColors? _dark(Object? raw) {
  if (raw is! Map<String, dynamic>) return null;
  final background = _colour(raw['background']), text = _colour(raw['text']);
  final accent = _colour(raw['accent']), button = _colour(raw['buttonText']);
  final surface = background != null && text != null;
  final brand = accent != null && button != null;
  if (!surface && !brand) return null;
  return InAppDarkColors(
    background: surface ? background : null,
    text: surface ? text : null,
    accent: brand ? accent : null,
    buttonText: brand ? button : null,
  );
}

InAppDesignStyle parseInAppStyle(Object? raw) {
  final s = raw is Map<String, dynamic> ? raw : const <String, dynamic>{};
  return InAppDesignStyle(
    background: _colour(s['background']),
    text: _colour(s['text']),
    accent: _colour(s['accent']),
    buttonText: _colour(s['buttonText']),
    radius: s['radius'] is int ? (s['radius'] as int).clamp(0, 32) : null,
    overlay: s['overlay'] is num
        ? (s['overlay'] as num).toDouble().clamp(0.0, 0.9)
        : null,
    dismissOnTapOutside: s['dismissOnTapOutside'] != false,
    closeButton: s['closeButton'] != false,
    animation:
        InAppAnimation.values
            .where((a) => a.name == s['animation'])
            .firstOrNull ??
        InAppAnimation.pop,
    dark: _dark(s['dark']),
  );
}
