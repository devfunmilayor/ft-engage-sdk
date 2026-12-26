import { familyName } from './adapt/theme.ts';
import type { EngageScheme, EngageShape } from './adapt/types.ts';

const ROLES = ['primary', 'onPrimary', 'surface', 'onSurface', 'onSurfaceMuted', 'outline'] as const;

export type LookColors = Partial<Record<(typeof ROLES)[number] | 'error', string>>;

/**
 * The brand-level colours, type and shape of one app, sent so the console can preview messages in them. It has no
 * field for anything about the person, their settings, their screen's size or what is on it.
 */
export interface EngageAppLook {
  light?: LookColors | null;
  dark?: LookColors | null;
  family?: string;
  headingFamily?: string;
  baseSize?: number;
  card?: number;
  button?: number;
  buttonHeight?: number;
  /** Where each value came from. */
  sources?: Record<string, 'auto' | 'mapped' | 'default'>;
}

/** Builds the look to report from what the developer declared and what was read, or null with no colour to report. */
export const appLookFrom = (dark: boolean, mapped: EngageShape & { scheme: EngageScheme }, auto: EngageShape & { scheme: EngageScheme }): EngageAppLook | null => {
  const sources: Record<string, 'auto' | 'mapped'> = {};
  const pick = <T>(name: string, mine: T | null | undefined, theirs: T | null | undefined): T | undefined => {
    const value = mine ?? theirs ?? undefined;
    if (value !== undefined) sources[name] = mine !== undefined && mine !== null ? 'mapped' : 'auto';
    return value;
  };
  const colors: LookColors = {};
  for (const role of ROLES) {
    const value = pick(role, mapped.scheme[role], auto.scheme[role]);
    if (value) colors[role] = value;
  }
  if (Object.keys(colors).length === 0) return null;
  const family = pick('family', familyName(mapped.font), familyName(auto.font));
  const headingFamily = pick('headingFamily', familyName(mapped.headingFont), familyName(auto.headingFont));
  const baseSize = pick('baseSize', mapped.baseSize, auto.baseSize);
  const card = pick('card', mapped.card, auto.card);
  const button = pick('button', mapped.button, auto.button);
  const buttonHeight = pick('height', mapped.buttonHeight, auto.buttonHeight);
  return {
    [dark ? 'dark' : 'light']: colors,
    ...(family ? { family } : {}),
    ...(headingFamily ? { headingFamily } : {}),
    ...(baseSize !== undefined ? { baseSize } : {}),
    ...(card !== undefined ? { card } : {}),
    ...(button !== undefined ? { button } : {}),
    ...(buttonHeight !== undefined ? { buttonHeight } : {}),
    sources,
  };
};

const clamp = (v: number, lo: number, hi: number) => Math.min(hi, Math.max(lo, Math.round(v * 10) / 10));

/** The body of `POST /v1/app-look`. `light` and `dark` are the last schemes seen of each mode. */
export const appLookBody = (
  look: EngageAppLook,
  about: { installId: string; platform: string; sdk: string; sdkVersion: string; appVersion?: string | undefined; build: 'release' | 'debug' },
  light: LookColors | null,
  dark: LookColors | null,
): Record<string, unknown> | null => {
  if (!light && !dark) return null;
  const { appVersion, ...rest } = about;
  const type = {
    ...(look.family ? { family: look.family } : {}),
    ...(look.headingFamily ? { headingFamily: look.headingFamily } : {}),
    ...(look.baseSize !== undefined ? { baseSize: clamp(look.baseSize, 8, 32) } : {}),
  };
  const shape = {
    ...(look.card !== undefined ? { card: clamp(look.card, 0, 64) } : {}),
    ...(look.button !== undefined ? { button: clamp(look.button, 0, 64) } : {}),
  };
  return {
    v: 1,
    ...rest,
    ...(appVersion && /^[A-Za-z0-9._+-]{1,32}$/.test(appVersion) ? { appVersion } : {}),
    schemes: { light, dark },
    ...(Object.keys(type).length ? { type } : {}),
    ...(Object.keys(shape).length ? { shape } : {}),
    ...(look.buttonHeight !== undefined ? { button: { height: clamp(look.buttonHeight, 24, 96) } } : {}),
    ...(look.sources && Object.keys(look.sources).length ? { sources: look.sources } : {}),
  };
};
