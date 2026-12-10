import type { KeyValueStorage } from './storage.ts';

/**
 * Where a link sent the person: a screen of your app with its parameters, or an address. Delivered by `onDeepLink`
 * both for links opened while the app is installed and, once, for the link that led to the install.
 */
export interface EngageDeepLink {
  /** The screen to open, such as `/cards/gold`, with `params` for anything left over. */
  route: string | null;
  params: Record<string, string>;
  /** Set when the link leads to an address rather than a screen. */
  url: string | null;
  source: string | null;
  campaign: string | null;
  /** The FT.Engage link this came from. */
  link: string | null;
  /** True for the link that led to the install, delivered after the first open. */
  deferred: boolean;
  /** How the install was matched: `referrer`, `click_id`, `probable` and so on. */
  method: string | null;
  /** `exact`, or `probable` for a match by network and OS version (iPhone). */
  confidence: 'exact' | 'probable' | null;
}

type Body = Record<string, unknown>;
const text = (v: unknown): string | null => (typeof v === 'string' && v !== '' ? v : null);

const fromValue = (value: Body, deferred: boolean, confidence: string | null): EngageDeepLink => {
  const params: Record<string, string> = {};
  if (value.params && typeof value.params === 'object') {
    for (const [k, v] of Object.entries(value.params as Body)) params[k] = String(v);
  }
  const level = confidence ?? text(value.confidence);
  return {
    route: text(value.route),
    params,
    url: text(value.url),
    source: text(value.source),
    campaign: text(value.campaign),
    link: text(value.link),
    deferred,
    method: text(value.method),
    confidence: level === 'probable' ? 'probable' : level === 'exact' ? 'exact' : null,
  };
};

/** Reads a link out of an `attribution/install` or `attribution/open` answer. */
export const deepLinkFromBody = (body: unknown, deferred = false): EngageDeepLink | null => {
  if (!body || typeof body !== 'object') return null;
  const b = body as Body;
  const confidence = text(b.confidence);
  if (b.deepLinkValue && typeof b.deepLinkValue === 'object') {
    const link = fromValue(b.deepLinkValue as Body, deferred, confidence);
    if (link.route || link.url) return link;
  }
  const plain = text(b.deepLink);
  if (!plain) return null;
  return {
    route: plain.startsWith('/') ? plain : null,
    params: {},
    url: plain.startsWith('/') ? null : plain,
    source: text(b.source),
    campaign: text(b.campaign),
    link: null,
    deferred,
    method: text(b.method),
    confidence: confidence === 'probable' ? 'probable' : confidence === 'exact' ? 'exact' : null,
  };
};

const WAITING = 'links.waiting';
const SEEN = 'links.seen';
const DEFERRED = 'links.deferred';
const WAIT_MS = 24 * 3_600_000;
const SEEN_MS = 5 * 60_000;
const MAX_SEEN = 20;

/**
 * Hands links to the app once. A link that arrives before the app has listened waits (one, the newest, kept across
 * restarts for a day), and a link already delivered in the last few minutes is not delivered again, so a launch link
 * replayed by the system does not navigate twice.
 */
export class DeepLinkHub {
  private readonly listeners = new Set<(link: EngageDeepLink) => void>();
  private waiting: EngageDeepLink | null = null;
  private readonly storage: KeyValueStorage;
  private readonly now: () => Date;

  constructor(storage: KeyValueStorage, now: () => Date) {
    this.storage = storage;
    this.now = now;
  }

  async load(): Promise<void> {
    try {
      const saved = await this.storage.get(WAITING);
      if (!saved) return;
      const parsed = JSON.parse(saved) as { link?: EngageDeepLink; at?: string };
      const at = Date.parse(parsed.at ?? '');
      if (!parsed.link || Number.isNaN(at) || this.now().getTime() - at > WAIT_MS) {
        await this.storage.remove(WAITING);
        return;
      }
      this.waiting = parsed.link;
      if (this.listeners.size > 0) queueMicrotask(() => void this.flush());
    } catch {
      await this.storage.remove(WAITING);
    }
  }

  /** Listens for links. Returns the function that stops listening. */
  subscribe(listener: (link: EngageDeepLink) => void): () => void {
    this.listeners.add(listener);
    if (this.waiting) queueMicrotask(() => void this.flush());
    return () => void this.listeners.delete(listener);
  }

  /** Gives `link` to the listeners, or keeps it until there is one. False for a replay. */
  async deliver(link: EngageDeepLink, key: string): Promise<boolean> {
    const now = this.now().getTime();
    const seen = await this.readSeen();
    for (const [k, at] of Object.entries(seen)) if (now - at > SEEN_MS) delete seen[k];
    if (key in seen) return false;
    seen[key] = now;
    const keys = Object.keys(seen);
    for (const k of keys.slice(0, Math.max(0, keys.length - MAX_SEEN))) delete seen[k];
    await this.storage.set(SEEN, JSON.stringify(seen));
    if (this.listeners.size > 0) {
      for (const l of [...this.listeners]) l(link);
    } else {
      this.waiting = link;
      await this.storage.set(WAITING, JSON.stringify({ link, at: new Date(now).toISOString() }));
    }
    return true;
  }

  async deferredDone(): Promise<boolean> {
    return (await this.storage.get(DEFERRED)) !== null;
  }

  async markDeferred(): Promise<void> {
    await this.storage.set(DEFERRED, '1');
  }

  async forget(): Promise<void> {
    this.waiting = null;
    for (const k of [WAITING, SEEN, DEFERRED]) await this.storage.remove(k);
  }

  private async readSeen(): Promise<Record<string, number>> {
    try {
      const parsed = JSON.parse((await this.storage.get(SEEN)) ?? '{}') as Record<string, unknown>;
      const out: Record<string, number> = {};
      for (const [k, v] of Object.entries(parsed)) if (typeof v === 'number') out[k] = v;
      return out;
    } catch {
      return {};
    }
  }

  private async flush(): Promise<void> {
    const link = this.waiting;
    if (!link || this.listeners.size === 0) return;
    this.waiting = null;
    await this.storage.remove(WAITING);
    for (const l of [...this.listeners]) l(link);
  }
}
