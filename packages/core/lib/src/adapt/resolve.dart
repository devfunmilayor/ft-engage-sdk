import 'dart:math';

import '../in_app_design.dart';
import 'colors.dart';
import 'env.dart';
import 'frame.dart';
import 'look.dart';

EngageLook? resolveLook(InAppDesign design, EngageLookEnv env) {
  if (design.adapt != 1) return null;
  try {
    final (colors, primaryOutline) = resolveColors(design, env);
    final frame = resolveFrame(design, env);
    final mapped = env.mapped;
    final auto = env.autoShape;
    final font = mapped.font ?? auto.font;
    return EngageLook(
      colors: colors,
      primaryOutline: primaryOutline,
      cardRadius: design.style.radius ?? mapped.card ?? auto.card ?? 16,
      buttonRadius: mapped.button ?? auto.button ?? 10,
      buttonHeight: max(44, mapped.buttonHeight ?? auto.buttonHeight ?? 48),
      font: font,
      headingFont: mapped.headingFont ?? auto.headingFont ?? font,
      baseSize: mapped.baseSize ?? auto.baseSize ?? 14,
      space: mapped.space ?? auto.space ?? 8,
      frame: frame,
      pages: resolvePages(design, frame),
      motion: env.reducedMotion
          ? InAppAnimation.none.name
          : design.style.animation.name,
      rtl: env.rtl,
      textScale: min(env.textScale, 2),
      dark: env.dark,
    );
  } on Object {
    return null;
  }
}
