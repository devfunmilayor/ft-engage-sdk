import { parseBlockBox } from './adapt/element_size.ts';
import type { BlockBox } from './adapt/element_size.ts';
import { parseSize } from './adapt/size.ts';
import type { InAppSize } from './adapt/size.ts';
import { parseAction } from './in_app_actions.ts';
import type { EngageAction } from './in_app_actions.ts';
import { parseFont } from './in_app_font.ts';
import type { DesignFont } from './in_app_font.ts';

export type { DesignFont } from './in_app_font.ts';

export type DesignLayout = 'modal' | 'banner' | 'sheet' | 'fullscreen' | 'carousel' | 'image' | 'custom';
export type DesignAnimation = 'fade' | 'slide' | 'pop' | 'none';

export interface Hotspot {
  x: number;
  y: number;
  w: number;
  h: number;
  label: string;
  actions: EngageAction[];
}

export type DesignAlign = 'start' | 'center' | 'end' | 'justify';

export type DesignBlock = { align?: DesignAlign; row?: number; font?: DesignFont; box?: BlockBox } & (
  | { type: 'heading'; text: string }
  | { type: 'text'; text: string }
  | { type: 'image'; url: string; alt: string; aspect: 'wide' | 'square' | 'tall' | 'fit'; hotspots: Hotspot[] }
  | { type: 'button'; label: string; style: 'primary' | 'secondary' | 'text'; actions: EngageAction[] }
  | { type: 'divider' }
  | { type: 'spacer'; size: number }
  | { type: 'rating'; kind: 'stars' | 'emoji'; event: string; label: string }
  | { type: 'countdown'; until: number; label: string }
  | { type: 'code'; code: string; label: string }
);

export interface DesignDarkColors {
  background?: string;
  text?: string;
  accent?: string;
  buttonText?: string;
}

export interface DesignStyle {
  background?: string;
  text?: string;
  accent?: string;
  buttonText?: string;
  radius?: number;
  overlay?: number;
  dismissOnTapOutside?: boolean;
  closeButton?: boolean;
  animation?: DesignAnimation;
  dark?: DesignDarkColors;
}

/** A version 2 design as the server sent it, cleaned on the device: unknown or unsafe parts are dropped. */
export interface InAppDesign {
  layout: DesignLayout;
  position: 'top' | 'center' | 'bottom';
  pages: Array<{ blocks: DesignBlock[] }>;
  custom: Record<string, unknown> | null;
  style: DesignStyle;
  adapt?: 1;
  size?: InAppSize;
}

const LAYOUTS: DesignLayout[] = ['modal', 'banner', 'sheet', 'fullscreen', 'carousel', 'image', 'custom'];
const COLOR = /^#[0-9A-Fa-f]{6}$/;
const ALIGNS: DesignAlign[] = ['start', 'center', 'end', 'justify'];
const NAME = /^[a-z][a-z0-9_.]{0,63}$/;

const text = (v: unknown, max: number): string | null => (typeof v === 'string' && v.trim() !== '' ? v.slice(0, max) : null);
const num = (v: unknown, lo: number, hi: number): number | null => (typeof v === 'number' && Number.isFinite(v) ? Math.min(hi, Math.max(lo, v)) : null);
const https = (v: unknown): string | null => {
  if (typeof v !== 'string' || v.length > 1024) return null;
  try {
    const u = new URL(v);
    return u.protocol === 'https:' && u.hostname ? v : null;
  } catch {
    return null;
  }
};
const actions = (raw: unknown): EngageAction[] => (Array.isArray(raw) ? raw.slice(0, 3).map(parseAction).filter((a): a is EngageAction => a !== null) : []);

const parseBlock = (raw: unknown): DesignBlock | null => {
  const block = parseContent(raw);
  if (!block) return null;
  const { align, row, font, box } = raw as Record<string, unknown>;
  const sized = parseBlockBox(box);
  const set = ['image', 'divider', 'spacer'].includes(block.type) ? null : parseFont(font);
  const aligned = ALIGNS.includes(align as DesignAlign) && (align !== 'justify' || block.type === 'text') ? (align as DesignAlign) : null;
  const grouped = Number.isInteger(row) && (row as number) >= 1 && (row as number) <= 12 ? (row as number) : null;
  return { ...block, ...(aligned ? { align: aligned } : {}), ...(grouped ? { row: grouped } : {}), ...(set ? { font: set } : {}), ...(sized ? { box: sized } : {}) };
};

const parseContent = (raw: unknown): DesignBlock | null => {
  if (!raw || typeof raw !== 'object') return null;
  const j = raw as Record<string, unknown>;
  switch (j.type) {
    case 'heading':
    case 'text': {
      const t = text(j.text, j.type === 'heading' ? 120 : 600);
      return t ? { type: j.type, text: t } : null;
    }
    case 'image': {
      const url = https(j.url);
      if (!url) return null;
      const hotspots: Hotspot[] = [];
      for (const h of Array.isArray(j.hotspots) ? j.hotspots.slice(0, 4) : []) {
        const o = h as Record<string, unknown>;
        const [x, y, w, hh] = [num(o?.x, 0, 1), num(o?.y, 0, 1), num(o?.w, 0, 1), num(o?.h, 0, 1)];
        const a = actions(o?.actions);
        if (x !== null && y !== null && w !== null && hh !== null && a.length > 0) hotspots.push({ x, y, w, h: hh, label: text(o.label, 60) ?? '', actions: a });
      }
      const aspect = ['wide', 'square', 'tall', 'fit'].includes(j.aspect as string) ? (j.aspect as 'wide' | 'square' | 'tall' | 'fit') : 'wide';
      return { type: 'image', url, alt: typeof j.alt === 'string' ? j.alt.slice(0, 300) : '', aspect, hotspots };
    }
    case 'button': {
      const label = text(j.label, 30);
      const a = actions(j.actions);
      if (!label || a.length === 0) return null;
      const style = ['primary', 'secondary', 'text'].includes(j.style as string) ? (j.style as 'primary' | 'secondary' | 'text') : 'primary';
      return { type: 'button', label, style, actions: a };
    }
    case 'divider':
      return { type: 'divider' };
    case 'spacer':
      return { type: 'spacer', size: Math.round(num(j.size, 4, 48) ?? 12) };
    case 'rating': {
      const event = typeof j.event === 'string' && NAME.test(j.event) ? j.event : 'inapp.rated';
      return { type: 'rating', kind: j.kind === 'emoji' ? 'emoji' : 'stars', event, label: text(j.label, 80) ?? '' };
    }
    case 'countdown': {
      const until = typeof j.until === 'string' ? Date.parse(j.until) : NaN;
      return Number.isNaN(until) ? null : { type: 'countdown', until, label: text(j.label, 80) ?? '' };
    }
    case 'code': {
      const code = text(j.code, 40);
      return code ? { type: 'code', code, label: text(j.label, 80) ?? '' } : null;
    }
    default:
      return null;
  }
};

const parseDark = (raw: unknown): DesignDarkColors | null => {
  if (!raw || typeof raw !== 'object') return null;
  const j = raw as Record<string, unknown>;
  const hex = (v: unknown): v is string => typeof v === 'string' && COLOR.test(v);
  const dark = {
    ...(hex(j.background) && hex(j.text) ? { background: j.background, text: j.text } : {}),
    ...(hex(j.accent) && hex(j.buttonText) ? { accent: j.accent, buttonText: j.buttonText } : {}),
  };
  return Object.keys(dark).length > 0 ? dark : null;
};

const parseStyle = (raw: unknown): DesignStyle => {
  if (!raw || typeof raw !== 'object') return {};
  const j = raw as Record<string, unknown>;
  const color = (v: unknown) => (typeof v === 'string' && COLOR.test(v) ? v : undefined);
  const radius = num(j.radius, 0, 32);
  const overlay = num(j.overlay, 0, 0.9);
  return {
    ...(color(j.background) ? { background: color(j.background)! } : {}),
    ...(color(j.text) ? { text: color(j.text)! } : {}),
    ...(color(j.accent) ? { accent: color(j.accent)! } : {}),
    ...(color(j.buttonText) ? { buttonText: color(j.buttonText)! } : {}),
    ...(radius !== null ? { radius: Math.round(radius) } : {}),
    ...(overlay !== null ? { overlay } : {}),
    ...(typeof j.dismissOnTapOutside === 'boolean' ? { dismissOnTapOutside: j.dismissOnTapOutside } : {}),
    ...(typeof j.closeButton === 'boolean' ? { closeButton: j.closeButton } : {}),
    ...(['fade', 'slide', 'pop', 'none'].includes(j.animation as string) ? { animation: j.animation as DesignAnimation } : {}),
    ...(parseDark(j.dark) ? { dark: parseDark(j.dark)! } : {}),
  };
};

/** Reads a design from the feed, or null when there is nothing worth drawing. */
export const parseDesign = (raw: unknown): InAppDesign | null => {
  if (!raw || typeof raw !== 'object') return null;
  const j = raw as Record<string, unknown>;
  if (!LAYOUTS.includes(j.layout as DesignLayout) || !Array.isArray(j.pages)) return null;
  const pages = j.pages
    .slice(0, 5)
    .map((p) => ({ blocks: Array.isArray((p as Record<string, unknown>)?.blocks) ? ((p as { blocks: unknown[] }).blocks.slice(0, 12).map(parseBlock).filter((b): b is DesignBlock => b !== null)) : [] }))
    .filter((p) => p.blocks.length > 0);
  const layout = j.layout as DesignLayout;
  const custom = j.custom && typeof j.custom === 'object' && !Array.isArray(j.custom) ? (j.custom as Record<string, unknown>) : null;
  if (pages.length === 0 && !(layout === 'custom' && custom)) return null;
  const position = ['top', 'center', 'bottom'].includes(j.position as string) ? (j.position as 'top' | 'center' | 'bottom') : layout === 'banner' ? 'top' : layout === 'sheet' ? 'bottom' : 'center';
  const size = parseSize(j.size);
  return { ...(size ? { size } : {}), layout, position, pages, custom, style: parseStyle(j.style), ...(j.adapt === 1 ? { adapt: 1 as const } : {}) };
};

/** The countdown as it is drawn: days (when there are any), hours, minutes and seconds, or "Ended". */
export const countdownText = (ms: number): string => {
  if (ms <= 0) return 'Ended';
  const t = Math.floor(ms / 1000);
  const pad = (n: number) => String(n).padStart(2, '0');
  const days = Math.floor(t / 86400);
  return `${days > 0 ? `${days}d ` : ''}${pad(Math.floor((t % 86400) / 3600))}:${pad(Math.floor((t % 3600) / 60))}:${pad(t % 60)}`;
};
