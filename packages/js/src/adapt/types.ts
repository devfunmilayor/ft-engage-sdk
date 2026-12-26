import type { DesignAlign, DesignAnimation } from '../in_app_design.ts';

export interface EngageScheme {
  surface?: string | null;
  onSurface?: string | null;
  onSurfaceMuted?: string | null;
  outline?: string | null;
  primary?: string | null;
  onPrimary?: string | null;
}

export interface EngageShape {
  card?: number;
  button?: number;
  buttonHeight?: number;
  font?: string;
  headingFont?: string;
  baseSize?: number;
  space?: number;
}

export interface EngageLookEnv {
  width: number;
  height: number;
  dark?: boolean;
  highContrast?: boolean;
  forcedColors?: boolean;
  reducedMotion?: boolean;
  rtl?: boolean;
  textScale?: number;
  mapped?: EngageShape & { light?: EngageScheme; dark?: EngageScheme };
  auto?: EngageShape & { colors?: EngageScheme };
  system?: EngageScheme;
}

export interface EngageColors {
  surface: string;
  onSurface: string;
  muted: string;
  outline: string;
  primary: string;
  onPrimary: string;
  accentText: string;
}

export interface EngageFrame {
  window: 'compact' | 'medium' | 'expanded';
  short: boolean;
  presentation: 'dialog' | 'sheet' | 'full' | 'banner';
  width: number;
  place: 'top' | 'center' | 'bottom' | 'topEnd' | 'bottomEnd';
  imageBeside: boolean;
  maxLines: number | null;
  stackButtons: boolean;
}

export interface EngagePageLook {
  rows: Array<{ blocks: number[]; stacked: boolean }>;
  aligns: Array<DesignAlign | null>;
}

export interface EngageLook {
  colors: EngageColors;
  primaryOutline: boolean;
  shape: { card: number; button: number; buttonHeight: number };
  font: { family: string | null; heading: string | null; baseSize: number };
  space: number;
  frame: EngageFrame;
  pages: EngagePageLook[];
  motion: DesignAnimation;
  dir: 'ltr' | 'rtl';
  textScale: number;
  dark: boolean;
}
