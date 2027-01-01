import type { KeyValueStorage } from './storage.ts';

export type PrivacyLevel = 'sensitive' | 'inputs' | 'text' | 'structure';
export type FrameReason = 'screen' | 'error' | 'before_error' | 'change';
export const MASKING_VERSION = 3;

/** How real-screen frames are taken and sent. Replay is off until you pass `frames` to `FtEngage.init`. */
export interface FrameConfig {
  level?: PrivacyLevel;
  maxPerVisit?: number;
  minGapMs?: number;
  dailyBytes?: number;
  everythingOnMobileData?: boolean;
  maskBudgetMs?: number;
}

export const frameDefaults = (c: FrameConfig = {}): Required<FrameConfig> => ({
  level: c.level ?? 'sensitive',
  maxPerVisit: c.maxPerVisit ?? 120,
  minGapMs: c.minGapMs ?? 500,
  dailyBytes: c.dailyBytes ?? 30 * 1024 * 1024,
  everythingOnMobileData: c.everythingOnMobileData ?? true,
  maskBudgetMs: c.maskBudgetMs ?? 250,
});

/** A masked frame ready to send: a picture, or a masked DOM snapshot on the web. */
export interface CapturedFrame {
  data: string;
  mime: 'image/webp' | 'image/jpeg' | 'image/png' | 'application/vnd.ft-engage.dom+json';
  width: number;
  height: number;
  hash: string;
  kind: 'image' | 'dom';
  /** Where placeholders were drawn in an image frame, for replay to animate over them. */
  masks?: Array<{ k: string; x: number; y: number; w: number; h: number; r: number }>;
}

/** An area as x, y, width and height. */
export type Zone = [number, number, number, number];

export const averageHash = (grey: number[]): string => {
  if (grey.length !== 64) throw new Error('needs 64 grey values');
  const mean = grey.reduce((a, b) => a + b, 0) / 64;
  let bits = 0n;
  for (const v of grey) bits = (bits << 1n) | (v >= mean ? 1n : 0n);
  return bits.toString(16).padStart(16, '0');
};

export const hashDistance = (a: string, b: string): number => {
  let x = BigInt(`0x${a}`) ^ BigInt(`0x${b}`);
  let n = 0;
  while (x > 0n) {
    n += Number(x & 1n);
    x >>= 1n;
  }
  return n;
};

const hex = (bytes: number) => Array.from(globalThis.crypto.getRandomValues(new Uint8Array(bytes)), (b) => b.toString(16).padStart(2, '0')).join('');
export const newFrameId = () => `f${hex(8)}`;
export const newReplaySid = () => `s${hex(4)}`;

/**
 * Sends frames within the data rules: error frames at once, the rest only on unmetered networks unless allowed,
 * never more than the daily budget, and nothing at all once the server says replay is off.
 */
export class FrameUploader {
  private waiting: Array<{ id: string; body: Record<string, unknown> }> = [];
  private readonly sent = new Set<string>();
  disabled = false;
  private readonly storage: KeyValueStorage;
  private readonly now: () => Date;
  private readonly config: Required<FrameConfig>;
  private readonly unmetered: () => boolean;
  private readonly post: (body: Record<string, unknown>) => Promise<number | null>;

  constructor(o: { storage: KeyValueStorage; now: () => Date; config: Required<FrameConfig>; unmetered: () => boolean; post: (body: Record<string, unknown>) => Promise<number | null> }) {
    this.storage = o.storage;
    this.now = o.now;
    this.config = o.config;
    this.unmetered = o.unmetered;
    this.post = o.post;
  }

  get waitingCount() {
    return this.waiting.length;
  }

  async add(id: string, body: Record<string, unknown>, urgent: boolean) {
    if (this.disabled) return;
    if (urgent) {
      await this.send(id, body);
      return;
    }
    this.waiting.push({ id, body });
    if (this.waiting.length > 30) this.waiting.splice(0, this.waiting.length - 30);
    await this.pump();
  }

  async sendNow(id: string) {
    const i = this.waiting.findIndex((w) => w.id === id);
    if (i < 0) return;
    const [item] = this.waiting.splice(i, 1);
    await this.send(item!.id, item!.body);
  }

  async pump() {
    if (this.disabled || this.waiting.length === 0) return;
    if (!this.config.everythingOnMobileData && !this.unmetered()) return;
    while (this.waiting.length > 0) {
      if (!(await this.send(this.waiting[0]!.id, this.waiting[0]!.body))) return;
      this.waiting.shift();
    }
  }

  clear() {
    this.waiting = [];
  }

  private async send(id: string, body: Record<string, unknown>): Promise<boolean> {
    if (this.sent.has(id)) return true;
    const size = Math.floor((String(body.data ?? '').length * 3) / 4);
    const day = this.now().toISOString().slice(0, 10);
    const saved = await this.storage.get('frames.budget');
    const used = saved?.startsWith(`${day}:`) ? Number(saved.slice(11)) || 0 : 0;
    if (used + size > this.config.dailyBytes) return true;
    const status = await this.post(body);
    if (status === 403) {
      this.disabled = true;
      this.waiting = [];
      return false;
    }
    if (status === null || status >= 500 || status === 429) return false;
    await this.storage.set('frames.budget', `${day}:${used + size}`);
    this.sent.add(id);
    return true;
  }
}

/** Collects replay events into chunks for `POST /v1/replay`. */
export class ReplayChunks {
  sid = newReplaySid();
  private started: number | null = null;
  private seq = 0;
  private events: Array<Record<string, unknown>> = [];
  private total = 0;

  add(event: Record<string, unknown>, at: Date): boolean {
    const now = at.getTime();
    this.started ??= now;
    const t = now - this.started;
    if (t < 0 || t > 86_400_000 || this.total >= 5000) return false;
    this.events.push({ ...event, t });
    this.total += 1;
    return true;
  }

  /** Flags the latest tap still waiting to be sent as the one that completed a rage burst. */
  markRage() {
    for (let i = this.events.length - 1; i >= 0; i--) {
      if (this.events[i]!.k !== 'tap') continue;
      this.events[i]!.rage = true;
      return;
    }
  }

  take(installId: string, platform: string): Record<string, unknown> | null {
    if (this.started === null || this.events.length === 0) return null;
    const batch = this.events.splice(0, 100);
    const chunk = { installId, sid: this.sid, seq: this.seq, startedAt: new Date(this.started).toISOString(), platform, events: batch };
    this.seq += 1;
    return chunk;
  }

  restart() {
    this.sid = newReplaySid();
    this.started = null;
    this.seq = 0;
    this.events = [];
    this.total = 0;
  }
}

/** Whether frames that are not about an error may be sent now: Wi-Fi, a wired network, or a desktop browser. */
export const browserUnmetered = (): boolean => {
  const nav = globalThis.navigator as (Navigator & { connection?: { type?: string; saveData?: boolean } }) | undefined;
  const c = nav?.connection;
  if (c?.saveData) return false;
  if (c?.type) return c.type === 'wifi' || c.type === 'ethernet';
  return !/Mobi|Android|iPhone|iPad/i.test(nav?.userAgent ?? '');
};
