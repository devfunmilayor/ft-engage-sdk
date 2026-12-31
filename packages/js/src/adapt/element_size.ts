/** How big one block is drawn. Mirrors core/lib/src/in_app_element_size.dart; both are held to the same fixtures. */
import { WIDE_FROM } from './size.ts';

export interface ElementBox {
  width?: number;
  widthPct?: number;
  height?: number;
  fit?: 'cover' | 'contain';
  gap?: number;
}

export interface BlockBox {
  phone: ElementBox;
  wide: ElementBox;
}

export interface ElementSize {
  width: number | null;
  height: number | null;
  fit: 'cover' | 'contain' | null;
  gap: number | null;
}

/** Block types whose height grows with the reader's text size. */
export const WORD_BLOCKS = ['heading', 'text', 'button', 'rating', 'countdown', 'code'];

const clamp = (v: number, low: number, high: number): number => Math.min(high, Math.max(low, v));
const record = (v: unknown): Record<string, unknown> | null =>
  typeof v === 'object' && v !== null && !Array.isArray(v) ? (v as Record<string, unknown>) : null;
const whole = (v: unknown, low: number, high: number): number | undefined =>
  typeof v === 'number' && Number.isFinite(v) ? clamp(Math.round(v), low, high) : undefined;

const box = (raw: unknown): ElementBox => {
  const r = record(raw) ?? {};
  const out: ElementBox = {};
  const width = whole(r.width, 24, 1600);
  const widthPct = width === undefined ? whole(r.widthPct, 5, 100) : undefined;
  const height = whole(r.height, 1, 1200);
  const gap = whole(r.gap, 0, 64);
  if (width !== undefined) out.width = width;
  if (widthPct !== undefined) out.widthPct = widthPct;
  if (height !== undefined) out.height = height;
  if (r.fit === 'cover' || r.fit === 'contain') out.fit = r.fit;
  if (gap !== undefined) out.gap = gap;
  return out;
};

const empty = (b: ElementBox): boolean => Object.keys(b).length === 0;

export const parseBlockBox = (raw: unknown): BlockBox | null => {
  const r = record(raw);
  if (!r) return null;
  const parsed = { phone: box(r.phone), wide: box(r.wide) };
  return empty(parsed.phone) && empty(parsed.wide) ? null : parsed;
};

/** Wide windows fall back to the phone's value field by field. Width and share are one field. */
export const boxFor = (b: BlockBox, windowWidth: number): ElementBox => {
  if (windowWidth < WIDE_FROM) return b.phone;
  const out = { ...b.phone, ...b.wide };
  if (b.wide.width !== undefined) delete out.widthPct;
  if (b.wide.widthPct !== undefined) delete out.width;
  return out;
};

export const resolveElementSize = (
  blockBox: BlockBox | null | undefined,
  type: string,
  windowWidth: number,
  room: number,
  textScale = 1,
): ElementSize | null => {
  if (!blockBox) return null;
  const own = boxFor(blockBox, windowWidth);
  if (empty(own)) return null;
  const space = Math.max(0, Math.floor(room));
  const asked = own.width ?? (own.widthPct === undefined ? null : Math.floor((space * own.widthPct) / 100 + 0.5));
  const width = asked === null ? null : Math.max(Math.min(asked, space), Math.min(24, space));
  let height = own.height ?? null;
  if (height !== null) {
    if (type === 'image' && asked !== null && width! < asked) height = Math.max(1, Math.floor((height * width!) / asked + 0.5));
    if (WORD_BLOCKS.includes(type)) height = Math.floor(height * clamp(textScale, 1, 2) + 0.5);
  }
  return { width, height, fit: own.fit ?? null, gap: own.gap ?? null };
};
