import type { InAppDesign } from '../in_app_design.ts';
import { resolveColors } from './colors.ts';
import { resolveFrame, resolvePages } from './frame.ts';
import type { EngageLook, EngageLookEnv } from './types.ts';

export const resolveLook = (design: InAppDesign, env: EngageLookEnv): EngageLook | null => {
  if (design.adapt !== 1) return null;
  try {
    const { colors, primaryOutline } = resolveColors(design, env);
    const frame = resolveFrame(design, env);
    const { mapped, auto } = env;
    const family = mapped?.font ?? auto?.font ?? null;
    return {
      colors,
      primaryOutline,
      shape: {
        card: design.style.radius ?? mapped?.card ?? auto?.card ?? 16,
        button: mapped?.button ?? auto?.button ?? 10,
        buttonHeight: Math.max(44, mapped?.buttonHeight ?? auto?.buttonHeight ?? 48),
      },
      font: { family, heading: mapped?.headingFont ?? auto?.headingFont ?? family, baseSize: mapped?.baseSize ?? auto?.baseSize ?? 14 },
      space: mapped?.space ?? auto?.space ?? 8,
      frame,
      pages: resolvePages(design, frame),
      motion: env.reducedMotion ? 'none' : (design.style.animation ?? 'pop'),
      dir: env.rtl ? 'rtl' : 'ltr',
      textScale: Math.min(env.textScale ?? 1, 2),
      dark: env.dark === true,
    };
  } catch {
    return null;
  }
};
