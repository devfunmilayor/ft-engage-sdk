// What a React Native app says about its look: the theme it passes (a React Navigation theme is accepted as it is)
// and what it declares. Pure, so it can be tested without React Native.
import { appLookFrom, mappedScheme, mappedShape, toHexColor } from '@ft-engage/sdk';
import type { EngageAppLook, EngageDesign, EngageLookEnv, EngageScheme, EngageShape } from '@ft-engage/sdk';

/** The shape of a React Navigation theme. Only these keys are read. */
export interface EngageNavigationTheme {
  dark?: boolean;
  colors?: { primary?: string; background?: string; card?: string; text?: string; border?: string };
  fonts?: { regular?: { fontFamily?: string }; heavy?: { fontFamily?: string } };
}

export interface LookSources {
  design?: EngageDesign | undefined;
  style?: { accent?: string; background?: string; text?: string; radius?: number } | undefined;
  theme?: EngageNavigationTheme | undefined;
}

export interface DeviceState {
  width: number;
  height: number;
  fontScale: number;
  dark: boolean;
  rtl: boolean;
}

const fontOf = (family: string | undefined) => (family && family !== 'System' ? family : undefined);

const read = (dark: boolean, { design, style, theme }: LookSources) => {
  const c = theme?.colors;
  const surface = toHexColor(c?.card ?? c?.background);
  const colors: EngageScheme = Object.fromEntries(
    Object.entries({ surface, onSurface: toHexColor(c?.text, surface), primary: toHexColor(c?.primary, surface), outline: toHexColor(c?.border, surface) }).filter(([, v]) => v !== null),
  );
  const themeShape: EngageShape = mappedShape({ font: fontOf(theme?.fonts?.regular?.fontFamily), headingFont: fontOf(theme?.fonts?.heavy?.fontFamily) } as EngageDesign);
  const declared = style ? ({ primary: style.accent, surface: style.background, onSurface: style.text, radius: style.radius } as EngageDesign) : undefined;
  return {
    colors,
    themeShape,
    shape: mappedShape(design, declared),
    light: mappedScheme(false, design, declared),
    dark: mappedScheme(true, design, declared),
    mode: theme?.dark ?? dark,
  };
};

export const rnLookEnv = (device: DeviceState, sources: LookSources = {}): EngageLookEnv => {
  const r = read(device.dark, sources);
  return {
    width: device.width,
    height: device.height,
    textScale: device.fontScale,
    rtl: device.rtl,
    dark: r.mode,
    mapped: { ...r.shape, light: r.light, dark: r.dark },
    auto: { ...r.themeShape, colors: r.colors },
  };
};

export const rnAppLook = (systemDark: boolean, sources: LookSources = {}): EngageAppLook | null => {
  const r = read(systemDark, sources);
  return appLookFrom(r.mode, { ...r.shape, scheme: r.mode ? r.dark : r.light }, { ...r.themeShape, scheme: r.colors });
};
