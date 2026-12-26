import type { InAppDesign } from '../in_app_design.ts';
import { contrastRatio, ensureContrast, mixColors, parseColor } from './color.ts';
import type { EngageColors, EngageLookEnv, EngageScheme } from './types.ts';

const BASE = { light: ['#FFFFFF', '#14161C'], dark: ['#16181D', '#F2F3F5'] } as const;
const PRIMARY = '#5B5BF6';
const ON_PRIMARY = '#FFFFFF';

export const resolveColors = (design: InAppDesign, env: EngageLookEnv): { colors: EngageColors; primaryOutline: boolean } => {
  const dark = env.dark === true;
  const forced = env.forcedColors === true;
  const [baseSurface, baseText] = BASE[dark ? 'dark' : 'light'];
  const s = design.style;
  const d = dark ? s.dark : undefined;
  const surfacePair = d?.background ? { background: d.background, text: d.text } : s;
  const brandPair = d?.accent ? { accent: d.accent, buttonText: d.buttonText } : s;
  const askSurface = forced ? null : parseColor(surfacePair.background);
  const askText = forced ? null : parseColor(surfacePair.text);
  const askAccent = forced ? null : parseColor(brandPair.accent);
  const askOnAccent = forced ? null : parseColor(brandPair.buttonText);
  const layers: Array<EngageScheme | undefined> = forced ? [env.system] : [dark ? env.mapped?.dark : env.mapped?.light, env.auto?.colors];
  const first = (key: keyof EngageScheme): string | null => layers.map((l) => parseColor(l?.[key])).find((c) => c !== null) ?? null;

  const surface = askSurface ?? first('surface') ?? baseSurface;
  let onSurface = askText ?? first('onSurface') ?? baseText;
  const custom = askSurface !== null || askText !== null;
  let muted = (custom ? null : first('onSurfaceMuted')) ?? mixColors(surface, onSurface, 85, 100);
  const outline = (custom ? null : first('outline')) ?? mixColors(surface, onSurface, contrastRatio(surface, '#000000') < contrastRatio(surface, '#FFFFFF') ? 18 : 16, 100);
  const primary = askAccent ?? first('primary') ?? PRIMARY;
  let onPrimary = askOnAccent ?? first('onPrimary') ?? ON_PRIMARY;

  const text = env.highContrast ? 7 : 4.5;
  const ui = env.highContrast ? 4.5 : 3;
  let accentText = primary;
  if (!forced) {
    onSurface = ensureContrast(onSurface, surface, text);
    muted = ensureContrast(muted, surface, text);
    onPrimary = ensureContrast(onPrimary, primary, text);
    accentText = ensureContrast(primary, surface, text);
  }
  return { colors: { surface, onSurface, muted, outline, primary, onPrimary, accentText }, primaryOutline: contrastRatio(primary, surface) < ui };
};
