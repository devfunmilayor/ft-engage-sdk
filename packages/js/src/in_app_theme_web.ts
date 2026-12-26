// What a web page says about its look, read for adaptive designs. Only page-wide values: the body's colours and font
// and the `--engage-*` custom properties. No element of the page is looked at.
import { isDarkColor, mappedScheme, mappedShape, toHexColor } from './adapt/theme.ts';
import type { EngageDesign, EngageDesignColors } from './adapt/theme.ts';
import type { EngageLookEnv, EngageScheme } from './adapt/types.ts';
import { appLookFrom } from './app_look.ts';
import type { EngageAppLook } from './app_look.ts';

/** What the developer declared in code. CSS custom properties are read from the page. */
export interface DeclaredLook {
  design?: EngageDesign | undefined;
  style?: { accent?: string; background?: string; text?: string; radius?: number; font?: string } | undefined;
}

type Styles = { getPropertyValue(name: string): string };

const windowOf = (doc: Document): (Window & typeof globalThis) | undefined => (doc.defaultView ?? (globalThis as { window?: unknown }).window) as (Window & typeof globalThis) | undefined;

const stylesOf = (doc: Document, el: Element | null | undefined): Styles | null => {
  try {
    return el ? (windowOf(doc)?.getComputedStyle?.(el) ?? null) : null;
  } catch {
    return null;
  }
};

/** Any CSS colour as `#RRGGBB`, letting the browser read the ones we cannot (`hsl()`, `oklch()`, names). */
const cssColor = (doc: Document, raw: string, under: string | null = null): string | null => {
  const value = raw.trim();
  if (!value) return null;
  const known = toHexColor(value, under);
  if (known || /^(#|rgba?\()/i.test(value)) return known;
  try {
    const canvas = doc.createElement('canvas') as HTMLCanvasElement;
    canvas.width = canvas.height = 1;
    const ctx = canvas.getContext?.('2d', { willReadFrequently: true });
    if (!ctx) return null;
    ctx.fillStyle = '#010203';
    ctx.fillStyle = value;
    if (ctx.fillStyle === '#010203') return null;
    ctx.fillRect(0, 0, 1, 1);
    const [r, g, b, a] = ctx.getImageData(0, 0, 1, 1).data;
    return toHexColor(`rgba(${r},${g},${b},${a! / 255})`, under);
  } catch {
    return null;
  }
};

const pixels = (raw: string, rootPx: number): number | undefined => {
  const found = /^(\d*\.?\d+)(px|rem)?$/.exec(raw.trim());
  return found ? Number(found[1]) * (found[2] === 'rem' ? rootPx : 1) : undefined;
};

const matches = (doc: Document, query: string): boolean => {
  try {
    return windowOf(doc)?.matchMedia?.(query)?.matches === true;
  } catch {
    return false;
  }
};

/** Everything an adaptive design needs to know about this page, right now. */
export const webLookEnv = (doc: Document, declared: DeclaredLook = {}): EngageLookEnv => {
  const w = windowOf(doc);
  const root = stylesOf(doc, doc.documentElement);
  const body = stylesOf(doc, doc.body) ?? root;
  const rootPx = pixels(root?.getPropertyValue('font-size') ?? '', 16) ?? 16;
  const textScale = Math.min(2, Math.max(1, rootPx / 16));

  const ownSurface = cssColor(doc, body?.getPropertyValue('background-color') ?? '') ?? cssColor(doc, root?.getPropertyValue('background-color') ?? '');
  const scheme = (root?.getPropertyValue('color-scheme') ?? '').trim();
  const dark = ownSurface ? isDarkColor(ownSurface) : scheme === 'dark' || scheme === 'only dark' ? true : scheme === 'light' || scheme === 'only light' ? false : matches(doc, '(prefers-color-scheme: dark)');
  // Text colour only means something together with the background it sits on.
  const onSurface = ownSurface ? cssColor(doc, body?.getPropertyValue('color') ?? '', ownSurface) : null;
  const colors: EngageScheme = ownSurface ? { surface: ownSurface, ...(onSurface ? { onSurface } : {}) } : {};

  const variable = (name: string) => (body?.getPropertyValue(`--engage-${name}`) ?? '').trim();
  const colorVars: EngageDesignColors = {};
  for (const [role, name] of [['surface', 'surface'], ['primary', 'primary'], ['onPrimary', 'on-primary'], ['onSurface', 'on-surface'], ['muted', 'muted'], ['outline', 'outline']] as const) {
    const found = cssColor(doc, variable(name), ownSurface);
    if (found) colorVars[role] = found;
  }
  const length = (name: string) => pixels(variable(name), rootPx);
  const vars: EngageDesign = {
    ...colorVars,
    radius: length('radius'),
    buttonRadius: length('button-radius'),
    buttonHeight: length('button-height'),
    font: variable('font') || undefined,
    headingFont: variable('heading-font') || undefined,
    baseSize: length('base-size'),
    space: length('space'),
  } as EngageDesign;
  const s = declared.style;
  const style = s ? ({ primary: s.accent, surface: s.background, onSurface: s.text, radius: s.radius, font: s.font } as EngageDesign) : undefined;
  const family = (body?.getPropertyValue('font-family') ?? '').replace(/[;{}<>]/g, '').trim();
  const bodyPx = pixels(body?.getPropertyValue('font-size') ?? '', rootPx);

  return {
    width: w?.innerWidth || doc.documentElement?.clientWidth || 360,
    height: w?.innerHeight || doc.documentElement?.clientHeight || 800,
    dark,
    highContrast: matches(doc, '(prefers-contrast: more)'),
    reducedMotion: matches(doc, '(prefers-reduced-motion: reduce)'),
    rtl: doc.documentElement?.getAttribute('dir') === 'rtl' || doc.body?.getAttribute('dir') === 'rtl' || body?.getPropertyValue('direction') === 'rtl',
    textScale,
    mapped: {
      ...mappedShape(declared.design, vars, style),
      // Custom properties follow the page's own theme switch, so they describe the mode showing now.
      light: mappedScheme(false, declared.design, dark ? undefined : colorVars, style),
      dark: mappedScheme(true, declared.design, dark ? colorVars : undefined, style),
    },
    auto: {
      colors,
      ...(family ? { font: family } : {}),
      // Measured against the root size, so the person's own text size is not part of it.
      ...(bodyPx ? { baseSize: Math.round((bodyPx / textScale) * 10) / 10 } : {}),
    },
  };
};

/** The page's look as it is reported, or null when there is nothing to say or high contrast has changed the page. */
export const webAppLook = (doc: Document, declared: DeclaredLook = {}): EngageAppLook | null => {
  if (matches(doc, '(prefers-contrast: more)') || matches(doc, '(forced-colors: active)')) return null;
  const env = webLookEnv(doc, declared);
  const mapped = env.mapped ?? {};
  const auto = env.auto ?? {};
  const base = auto.baseSize !== undefined ? Math.min(32, Math.max(8, auto.baseSize)) : undefined;
  return appLookFrom(env.dark === true, { ...mapped, scheme: (env.dark ? mapped.dark : mapped.light) ?? {} }, { ...auto, ...(base !== undefined ? { baseSize: base } : {}), scheme: auto.colors ?? {} });
};

/** Calls `changed` when the page's theme, direction or size may have changed. Returns a function that stops. */
export const watchPage = (doc: Document, changed: () => void): (() => void) => {
  const w = windowOf(doc);
  const stops: Array<() => void> = [];
  let timer: ReturnType<typeof setTimeout> | null = null;
  const soon = () => {
    timer ??= setTimeout(() => {
      timer = null;
      changed();
    }, 100);
  };
  try {
    const Observer = w?.MutationObserver;
    if (Observer && doc.documentElement) {
      const observer = new Observer(soon);
      for (const el of [doc.documentElement, doc.body]) if (el) observer.observe(el, { attributes: true });
      stops.push(() => observer.disconnect());
    }
    const media = w?.matchMedia?.('(prefers-color-scheme: dark)');
    media?.addEventListener?.('change', soon);
    stops.push(() => media?.removeEventListener?.('change', soon));
    w?.addEventListener?.('resize', soon);
    stops.push(() => w?.removeEventListener?.('resize', soon));
  } catch {
    // A page without these keeps the look it was drawn with.
  }
  return () => {
    if (timer) clearTimeout(timer);
    stops.forEach((stop) => stop());
  };
};

