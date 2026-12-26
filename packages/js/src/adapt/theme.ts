import { contrastRatio, mixColors, parseColor } from './color.ts';
import type { EngageScheme, EngageShape } from './types.ts';

/** Your app's colours for one mode, for `EngageDesign.light` and `EngageDesign.dark`. */
export interface EngageDesignColors {
  primary?: string;
  onPrimary?: string;
  surface?: string;
  onSurface?: string;
  muted?: string;
  outline?: string;
}

/**
 * Tells messages designed to match your app what the SDK cannot read for itself. Colours are `#RRGGBB`; the ones
 * given at the top apply in light and dark mode and `light` or `dark` replace them for one mode. A colour set on
 * the campaign still wins. Messages saved without "match the app" are not affected.
 */
export interface EngageDesign extends EngageDesignColors {
  light?: EngageDesignColors;
  dark?: EngageDesignColors;
  /** Corner radius of the message. */
  radius?: number;
  buttonRadius?: number;
  buttonHeight?: number;
  /** A font family your app loads. */
  font?: string;
  headingFont?: string;
  /** The size of your body text. */
  baseSize?: number;
  /** The spacing unit, 8 by default. */
  space?: number;
}

const ROLES = ['primary', 'onPrimary', 'surface', 'onSurface', 'muted', 'outline'] as const;

/** A colour as the resolver takes it: `#RRGGBB`, from `#RGB`, `#RRGGBB(AA)` or `rgb()`, blended over `under` when see-through. */
export const toHexColor = (raw: unknown, under: string | null = null): string | null => {
  if (typeof raw !== 'string') return null;
  const value = raw.trim();
  let rgb: number[] | null = null;
  let alpha = 1;
  const hex = /^#([0-9a-f]{3}|[0-9a-f]{6}|[0-9a-f]{8})$/i.exec(value)?.[1];
  if (hex) {
    const full = hex.length === 3 ? [...hex].map((c) => c + c).join('') : hex;
    rgb = [0, 2, 4].map((i) => Number.parseInt(full.slice(i, i + 2), 16));
    if (full.length === 8) alpha = Number.parseInt(full.slice(6), 16) / 255;
  } else {
    const found = /^rgba?\(\s*([\d.]+)[\s,]+([\d.]+)[\s,]+([\d.]+)(?:\s*[,/]\s*([\d.]+)(%?))?\s*\)$/i.exec(value);
    if (found) {
      rgb = [found[1], found[2], found[3]].map((v) => Math.min(255, Math.round(Number(v))));
      if (found[4] !== undefined) alpha = Number(found[4]) / (found[5] ? 100 : 1);
    }
  }
  if (!rgb || rgb.some((v) => Number.isNaN(v)) || !(alpha > 0)) return null;
  const solid = parseColor(`#${rgb.map((v) => v.toString(16).padStart(2, '0')).join('')}`)!;
  if (alpha >= 1) return solid;
  return under ? mixColors(under, solid, Math.round(alpha * 100), 100) : null;
};

export const isDarkColor = (color: string): boolean => contrastRatio(color, '#000000') < contrastRatio(color, '#FFFFFF');

/**
 * The developer's declared colours for one mode, first hit per role: the layers in order, each already chosen for
 * that mode.
 */
export const mappedScheme = (dark: boolean, ...layers: Array<EngageDesign | EngageDesignColors | undefined>): EngageScheme => {
  const values: Partial<Record<(typeof ROLES)[number], string>> = {};
  for (const layer of layers) {
    if (!layer) continue;
    const mode = (layer as EngageDesign)[dark ? 'dark' : 'light'];
    for (const role of ROLES) {
      const found = toHexColor(mode?.[role] ?? layer[role], values.surface ?? null);
      if (found && !values[role]) values[role] = found;
    }
  }
  const { muted, ...rest } = values;
  return { ...rest, ...(muted ? { onSurfaceMuted: muted } : {}) };
};

const number = (v: unknown, lo: number, hi: number): number | undefined => (typeof v === 'number' && Number.isFinite(v) ? Math.min(hi, Math.max(lo, v)) : undefined);
const font = (v: unknown): string | undefined => (typeof v === 'string' && v.trim() !== '' ? v.replace(/[;{}<>]/g, '').trim().slice(0, 200) : undefined);

/** The declared shape and type, first hit per value. */
export const mappedShape = (...layers: Array<EngageDesign | undefined>): EngageShape => {
  const pick = <T>(read: (l: EngageDesign) => T | undefined): T | undefined => {
    for (const l of layers) {
      const v = l ? read(l) : undefined;
      if (v !== undefined) return v;
    }
    return undefined;
  };
  const shape: Record<string, unknown> = {
    card: pick((l) => number(l.radius, 0, 64)),
    button: pick((l) => number(l.buttonRadius, 0, 64)),
    buttonHeight: pick((l) => number(l.buttonHeight, 24, 96)),
    font: pick((l) => font(l.font)),
    headingFont: pick((l) => font(l.headingFont)),
    baseSize: pick((l) => number(l.baseSize, 8, 32)),
    space: pick((l) => number(l.space, 2, 24)),
  };
  return Object.fromEntries(Object.entries(shape).filter(([, v]) => v !== undefined)) as EngageShape;
};

/** The name of one font family for the app look: the first that is not a system alias, or undefined. */
export const familyName = (stack: string | null | undefined): string | undefined => {
  for (const part of (stack ?? '').split(',')) {
    const name = part.trim().replace(/^["']|["']$/g, '');
    if (!name) continue;
    if (/^(-apple-system|BlinkMacSystemFont|system-ui|ui-[a-z-]+|sans-serif|serif|monospace|cursive|fantasy|System)$/i.test(name)) return undefined;
    return /^[A-Za-z0-9 _-]{1,64}$/.test(name) ? name : undefined;
  }
  return undefined;
};
