const channel = (v: number): number => {
  const s = v / 255;
  return s <= 0.04045 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4;
};

const channels = (hex: string): [number, number, number] => {
  const n = Number.parseInt(hex.slice(1), 16);
  return [(n >> 16) & 255, (n >> 8) & 255, n & 255];
};

const toHex = (rgb: number[]): string => `#${rgb.map((v) => v.toString(16).padStart(2, '0')).join('').toUpperCase()}`;

const luminance = (hex: string): number => {
  const [r, g, b] = channels(hex);
  return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b);
};

export const contrastRatio = (a: string, b: string): number => {
  const x = luminance(a);
  const y = luminance(b);
  return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05);
};

export const mixColors = (from: string, to: string, k: number, steps: number): string => {
  const other = channels(to);
  return toHex(channels(from).map((v, i) => Math.floor((v * (steps - k) + other[i]! * k + Math.floor(steps / 2)) / steps)));
};

export const parseColor = (raw: unknown): string | null => (typeof raw === 'string' && /^#[0-9A-Fa-f]{6}$/.test(raw) ? raw.toUpperCase() : null);

export const ensureContrast = (fg: string, bg: string, min: number): string => {
  if (contrastRatio(fg, bg) >= min) return fg.toUpperCase();
  const pole = contrastRatio('#000000', bg) >= contrastRatio('#FFFFFF', bg) ? '#000000' : '#FFFFFF';
  for (let k = 1; k <= 16; k++) {
    const c = mixColors(fg, pole, k, 16);
    if (contrastRatio(c, bg) >= min) return c;
  }
  return pole;
};
