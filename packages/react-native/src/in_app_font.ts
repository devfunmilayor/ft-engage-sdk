import { Platform } from 'react-native';
import type { DesignFont } from '@ft-engage/sdk';

/** The fonts your app ships that designs may name: `{ 'Inter': 'Inter-Regular' }`. */
export type EngageFonts = Record<string, string>;

const generic = (family: string): string | undefined => {
  const ios = Platform.OS === 'ios';
  if (family === 'system') return ios ? 'System' : 'sans-serif';
  if (family === 'serif') return ios ? 'Georgia' : 'serif';
  if (family === 'mono') return ios ? 'Menlo' : 'monospace';
  return undefined;
};

/**
 * The text style a block asked for, to spread over its own. Empty when it asked for nothing. A named font is used only
 * when it is listed in `fonts`, because iOS stops on a family it does not have.
 */
export const fontStyle = (font: DesignFont | undefined, size: number, fonts?: EngageFonts) => {
  if (!font) return {};
  const family = font.family === undefined ? undefined : (generic(font.family) ?? fonts?.[font.family]);
  return {
    ...(family ? { fontFamily: family } : {}),
    ...(font.weight === undefined ? {} : { fontWeight: String(font.weight) as '400' }),
    ...(font.size === undefined ? {} : { fontSize: font.size }),
    ...(font.lineHeight === undefined ? (font.size === undefined ? {} : { lineHeight: font.size * 1.4 }) : { lineHeight: (font.size ?? size) * font.lineHeight }),
    ...(font.letterSpacing === undefined ? {} : { letterSpacing: font.letterSpacing }),
    ...(font.italic ? { fontStyle: 'italic' as const } : {}),
  };
};
