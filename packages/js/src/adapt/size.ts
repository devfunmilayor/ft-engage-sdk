/** How big a message is drawn. Mirrors core/lib/src/in_app_size.dart; both are held to the same fixtures. */
export const WIDE_FROM = 600;

export interface SizeAxis {
  pct: number;
  min?: number;
  max?: number;
}

export interface SizeBox {
  width?: SizeAxis;
  height?: SizeAxis;
  radius?: number;
  padding?: number;
  position?: 'top' | 'center' | 'bottom';
  fit?: 'cover' | 'contain';
  aspect?: number;
}

export interface InAppSize {
  phone: SizeBox;
  wide: SizeBox;
}

export interface SizeWindow {
  width: number;
  height: number;
  safeTop?: number;
  safeBottom?: number;
  safeLeft?: number;
  safeRight?: number;
  textScale?: number;
}

export interface FrameSize {
  width: number | null;
  height: number | null;
  maxWidth: number;
  maxHeight: number;
  /** Space kept between the box and the edges of the safe area. */
  margin: number;
  radius: number | null;
  padding: number | null;
  position: 'top' | 'center' | 'bottom' | null;
  fit: 'cover' | 'contain' | null;
  aspect: number | null;
}

const clamp = (v: number, low: number, high: number): number => Math.min(high, Math.max(low, v));
const record = (v: unknown): Record<string, unknown> | null =>
  typeof v === 'object' && v !== null && !Array.isArray(v) ? (v as Record<string, unknown>) : null;
const whole = (v: unknown, low: number, high: number): number | undefined =>
  typeof v === 'number' && Number.isFinite(v) ? clamp(Math.round(v), low, high) : undefined;

const axis = (raw: unknown, lowest: number): SizeAxis | undefined => {
  const r = record(raw);
  const pct = r ? whole(r.pct, lowest, 100) : undefined;
  if (!r || pct === undefined) return undefined;
  const min = whole(r.min, 44, 1200);
  const max = whole(r.max, 44, 1600);
  return { pct, ...(min === undefined ? {} : { min }), ...(max === undefined ? {} : { max }) };
};

const box = (raw: unknown): SizeBox => {
  const r = record(raw) ?? {};
  const out: SizeBox = {};
  const width = axis(r.width, 20);
  const height = axis(r.height, 10);
  const radius = whole(r.radius, 0, 48);
  const padding = whole(r.padding, 0, 48);
  if (width) out.width = width;
  if (height) out.height = height;
  if (radius !== undefined) out.radius = radius;
  if (padding !== undefined) out.padding = padding;
  if (r.position === 'top' || r.position === 'center' || r.position === 'bottom') out.position = r.position;
  if (r.fit === 'cover' || r.fit === 'contain') out.fit = r.fit;
  if (typeof r.aspect === 'number' && Number.isFinite(r.aspect)) out.aspect = clamp(r.aspect, 0.5, 4);
  return out;
};

const empty = (b: SizeBox): boolean => Object.keys(b).length === 0;

export const parseSize = (raw: unknown): InAppSize | null => {
  const r = record(raw);
  if (!r) return null;
  const size = { phone: box(r.phone), wide: box(r.wide) };
  return empty(size.phone) && empty(size.wide) ? null : size;
};

const points = (a: SizeAxis, room: number): number => {
  let v = Math.floor((room * a.pct) / 100 + 0.5);
  if (a.min !== undefined) v = Math.max(v, a.min);
  if (a.max !== undefined) v = Math.min(v, a.max);
  return v;
};

/** Null means the message has no size for this window, so it is drawn as before. */
export const resolveSize = (size: InAppSize | null | undefined, layout: string, window: SizeWindow): FrameSize | null => {
  if (!size) return null;
  const b = window.width >= WIDE_FROM ? { ...size.phone, ...size.wide } : size.phone;
  if (empty(b)) return null;
  const roomW = Math.floor(Math.max(0, window.width - (window.safeLeft ?? 0) - (window.safeRight ?? 0)));
  const roomH = Math.floor(Math.max(0, window.height - (window.safeTop ?? 0) - (window.safeBottom ?? 0)));
  const share = layout === 'banner' ? 0.5 : layout === 'sheet' ? 0.92 : 1;
  const capH = Math.floor(roomH * share);
  const width = b.width ? Math.min(roomW, Math.max(points(b.width, roomW), Math.min(200, roomW))) : null;
  const margin = layout === 'sheet' || layout === 'fullscreen' ? 0 : width === null ? 16 : Math.min(16, Math.floor((roomW - width) / 2));
  let height: number | null = null;
  if (b.height) {
    let h = points(b.height, roomH);
    if (layout !== 'image') h = Math.floor(h * clamp(window.textScale ?? 1, 1, 2) + 0.5);
    const floor = Math.min(layout === 'banner' ? 64 : 120, capH);
    height = Math.min(capH, roomH - margin * 2, Math.max(h, floor));
  }
  return {
    width,
    height,
    maxWidth: roomW,
    maxHeight: capH,
    margin,
    radius: b.radius ?? null,
    padding: b.padding === undefined ? null : Math.min(b.padding, Math.floor((width ?? roomW) / 8)),
    position: layout === 'sheet' || layout === 'fullscreen' ? null : (b.position ?? null),
    fit: b.fit ?? null,
    aspect: b.aspect ?? null,
  };
};
