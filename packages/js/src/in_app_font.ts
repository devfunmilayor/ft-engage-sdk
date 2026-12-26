/** How one block of words is set. Anything left out keeps your app's own look. */
export interface DesignFont {
  /** `system`, `serif`, `mono`, or the name of a font your app already ships. */
  family?: string;
  /** 100 to 900 in steps of 100. */
  weight?: number;
  /** Logical points at the normal text size; the person's text size setting still applies. */
  size?: number;
  /** A multiple of the size. */
  lineHeight?: number;
  letterSpacing?: number;
  italic?: boolean;
}

const NAME = /^[A-Za-z0-9 _-]{1,48}$/;
const within = (v: unknown, lo: number, hi: number): number | undefined => (typeof v === 'number' && Number.isFinite(v) && v >= lo && v <= hi ? v : undefined);

/** Reads a `font` object, keeping only the parts that are valid. */
export const parseFont = (raw: unknown): DesignFont | null => {
  if (!raw || typeof raw !== 'object') return null;
  const j = raw as Record<string, unknown>;
  const weight = within(j.weight, 100, 900);
  const size = within(j.size, 10, 48);
  const lineHeight = within(j.lineHeight, 0.9, 2.2);
  const letterSpacing = within(j.letterSpacing, -1, 6);
  const font: DesignFont = {
    ...(typeof j.family === 'string' && NAME.test(j.family) ? { family: j.family } : {}),
    ...(weight !== undefined ? { weight: Math.floor(weight / 100) * 100 } : {}),
    ...(size !== undefined ? { size: Math.round(size) } : {}),
    ...(lineHeight !== undefined ? { lineHeight } : {}),
    ...(letterSpacing !== undefined ? { letterSpacing } : {}),
    ...(j.italic === true ? { italic: true } : {}),
  };
  return Object.keys(font).length > 0 ? font : null;
};

const GENERIC: Record<string, string> = {
  system: 'system-ui,-apple-system,Segoe UI,Roboto,sans-serif',
  serif: 'Georgia,"Times New Roman",serif',
  mono: 'ui-monospace,Menlo,Consolas,monospace',
};

/** The CSS of a block's font. Sizes are in `rem`, so the person's text size setting still applies. */
export const fontCss = (font: DesignFont, fallback: string): string =>
  [
    font.family === undefined ? '' : `font-family:${GENERIC[font.family] ?? `"${font.family}",${fallback}`}`,
    font.weight === undefined ? '' : `font-weight:${font.weight}`,
    font.size === undefined ? '' : `font-size:${font.size / 16}rem`,
    font.lineHeight === undefined ? '' : `line-height:${font.lineHeight}`,
    font.letterSpacing === undefined ? '' : `letter-spacing:${font.letterSpacing}px`,
    font.italic ? 'font-style:italic' : '',
  ]
    .filter(Boolean)
    .join(';');
