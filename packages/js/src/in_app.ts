import { InAppCalm } from './in_app_calm.ts';
import { parseDesign } from './in_app_design.ts';
import type { InAppDesign } from './in_app_design.ts';
import type { KeyValueStorage } from './storage.ts';

export type InAppLayout = 'modal' | 'banner';
export type InAppPosition = 'top' | 'center' | 'bottom';
export type InAppPart = 'image' | 'title' | 'body' | 'button';

/** A message to show inside the app, as the server sent it. */
export interface InAppMessage {
  id: string;
  triggerEvent: string;
  triggerScreen: string | null;
  layout: InAppLayout;
  position: InAppPosition;
  parts: InAppPart[];
  title: string;
  body: string;
  buttonLabel: string | null;
  actionUrl: string | null;
  imageUrl: string | null;
  delayMs: number;
  maxShows: number;
  minHoursBetween: number;
  updatedAt: number | null;
  direct: boolean;
  /** The version 2 design, or null for the plain card. */
  design: InAppDesign | null;
  /** 0 to 100, default 50. Higher is offered first. */
  priority: number;
  /** In the holdout: never shown, only reported as held back. */
  holdout: boolean;
  /** The place inside your screens this message fills, instead of showing over the app. */
  slot?: string;
  /** Not a promotion: never held back, and not counted towards the daily pop-up limit. */
  essential?: boolean;
}

const ANSWER_WITHIN_MS = 30_000;

/** An id a slot can have. */
export const SLOT_ID = /^[a-z][a-z0-9_]{0,39}$/;

const PARTS: InAppPart[] = ['image', 'title', 'body', 'button'];
const clamp = (v: unknown, lo: number, hi: number, fallback: number) => (typeof v === 'number' && Number.isInteger(v) ? Math.min(hi, Math.max(lo, v)) : fallback);
const https = (v: unknown): string | null => {
  if (typeof v !== 'string') return null;
  try {
    const u = new URL(v);
    return u.protocol === 'https:' && u.hostname ? v : null;
  } catch {
    return null;
  }
};

/** Reads one message from the feed, or null when it is not well formed. */
export const parseInApp = (raw: unknown): InAppMessage | null => {
  if (!raw || typeof raw !== 'object') return null;
  const j = raw as Record<string, any>;
  const trigger = j.trigger as Record<string, unknown> | undefined;
  if (typeof j.id !== 'string' || typeof trigger?.event !== 'string' || typeof j.title !== 'string' || typeof j.body !== 'string') return null;
  const layout: InAppLayout = j.layout === 'banner' ? 'banner' : 'modal';
  const imageUrl = https(j.imageUrl);
  const buttonLabel = typeof j.buttonLabel === 'string' && j.buttonLabel !== '' ? j.buttonLabel : null;
  const order: InAppPart[] = Array.isArray(j.blocks) ? j.blocks.filter((b: unknown): b is InAppPart => PARTS.includes(b as InAppPart)) : PARTS;
  const parts = order.filter((p) => (p !== 'image' || imageUrl) && (p !== 'button' || buttonLabel));
  for (const p of ['title', 'body'] as const) if (!parts.includes(p)) parts.push(p);
  const position: InAppPosition = ['top', 'center', 'bottom'].includes(j.position) ? j.position : layout === 'modal' ? 'center' : 'top';
  const updated = typeof j.updatedAt === 'string' ? Date.parse(j.updatedAt) : NaN;
  return {
    id: j.id,
    triggerEvent: trigger.event,
    triggerScreen: typeof trigger.screen === 'string' ? trigger.screen : null,
    layout,
    position,
    parts,
    title: j.title,
    body: j.body,
    buttonLabel,
    actionUrl: typeof j.actionUrl === 'string' ? j.actionUrl : null,
    imageUrl,
    delayMs: clamp(j.delaySeconds, 0, 60, 0) * 1000,
    maxShows: clamp(j.maxShows, 1, 20, 1),
    minHoursBetween: clamp(j.minHoursBetween, 0, 720, 24),
    updatedAt: Number.isNaN(updated) ? null : updated,
    direct: j.direct === true,
    design: parseDesign(j.design),
    priority: clamp(j.priority, 0, 100, 50),
    holdout: j.holdout === true,
    ...(typeof j.slot === 'string' && SLOT_ID.test(j.slot) ? { slot: j.slot } : {}),
    ...(j.essential === true ? { essential: true } : {}),
  };
};

const parseFeed = (body: string | null): InAppMessage[] | null => {
  if (body === null) return null;
  try {
    const list = (JSON.parse(body) as { messages?: unknown[] }).messages;
    return Array.isArray(list) ? list.map(parseInApp).filter((m): m is InAppMessage => m !== null) : null;
  } catch {
    return null;
  }
};

export interface InAppOptions {
  storage: KeyValueStorage;
  now: () => Date;
  track: (name: string, props: Record<string, string>) => void;
  fetch: () => Promise<string | null>;
  refreshEveryMs?: number;
  /** The current session, so a view of a message in a slot is reported once per session. */
  session?: () => string | null;
  /** False when the person has not agreed or said no: a slot then draws nothing. */
  consented?: () => boolean;
}

/**
 * Decides on the device which in-app message to show and when, the same way on every platform. Live
 * messages are kept on the device so they still appear offline. Only one message is on screen at a time.
 */
export class InAppEngine {
  private list: InAppMessage[] = [];
  private raw = '[]';
  private history: Record<string, { shows: number; last: number; held?: boolean; gone?: boolean }> = {};
  private turn = 0;
  private readonly changes = new Set<() => void>();
  private readonly viewed = new Map<string, string | null>();
  private onScreen: string | null = null;
  private waiting = false;
  /** A message that came due before anything could draw it, as at launch. */
  private parked: InAppMessage | null = null;
  /** Events that matched nothing, so a message that arrives moments later can still answer them. */
  private readonly unanswered = new Map<string, { screen: string | null; at: number }>();
  private fetchedAt = 0;
  private readonly listeners = new Set<(m: InAppMessage) => void>();
  private readonly options: InAppOptions;

  private readonly calm: InAppCalm;
  private readonly withdrawals = new Set<(m: InAppMessage) => void>();
  private showing: InAppMessage | null = null;

  constructor(options: InAppOptions) {
    this.options = options;
    this.calm = new InAppCalm(options.storage, options.now);
  }

  /** Screens where nothing shows, besides those marked in the console. Use the names you report as screens. */
  set sensitiveScreens(screens: Iterable<string>) {
    this.quieten(() => (this.calm.appScreens = new Set(screens)));
  }

  /** The person is now on `screen`. */
  screenChanged(screen: string) {
    this.quieten(() => (this.calm.screen = screen));
  }

  /** A payment just failed: promotions wait if the console says so. */
  paymentFailed() {
    this.calm.paymentFailed();
    this.changed();
  }

  /** Listen for a message on screen that must be taken down, because the person reached a marked screen. */
  onWithdraw(listener: (m: InAppMessage) => void): () => void {
    this.withdrawals.add(listener);
    return () => this.withdrawals.delete(listener);
  }

  get messages(): readonly InAppMessage[] {
    return this.list;
  }

  async load() {
    this.raw = (await this.options.storage.get('inapp.messages')) ?? '{"messages":[]}';
    this.list = parseFeed(this.raw) ?? [];
    this.calm.read(this.raw);
    await this.calm.load();
    try {
      this.history = JSON.parse((await this.options.storage.get('inapp.history')) ?? '{}');
    } catch {
      this.history = {};
    }
  }

  /** Fetches the live messages, at most once per refresh period unless forced. */
  async refresh(force = false) {
    const now = this.options.now().getTime();
    if (!force && this.fetchedAt && now - this.fetchedAt < (this.options.refreshEveryMs ?? 300_000)) return;
    const before = this.fetchedAt;
    this.fetchedAt = now;
    const turn = ++this.turn;
    const body = await this.options.fetch().catch(() => null);
    const parsed = parseFeed(body);
    // An answer that arrives after a newer request's is out of date.
    if (turn !== this.turn) return;
    if (parsed === null) {
      // Nothing was learned, so the next call may try again at once.
      this.fetchedAt = before;
      return;
    }
    this.list = parsed;
    this.calm.read(body);
    await this.options.storage.set('inapp.messages', body!);
    this.changed();
    this.offerDirect();
    this.answerRecent();
  }

  /** Called with every tracked event. Offers at most one matching message. */
  onEvent(name: string, screen: string | null) {
    if (screen !== null) this.screenChanged(screen);
    if (name.startsWith('inapp.')) return;
    if (this.calm.note(name)) this.changed();
    this.match(name, screen, this.options.now().getTime());
  }

  /**
   * Offers a message for an event that happened `at`. Kept apart from `onEvent` so an event answered late does not
   * move the screen back or start a payment hold again.
   */
  private match(name: string, screen: string | null, at: number) {
    if (this.onScreen !== null || this.waiting) return;
    const now = this.options.now().getTime();
    const matching = this.list.filter((m) => !m.slot && m.triggerEvent === name && (m.triggerScreen === null || m.triggerScreen === screen) && this.allowed(m, now));
    for (const m of matching) if (m.holdout && !this.history[m.id]?.held) this.hold(m);
    const pick = matching
      .filter((m) => !m.holdout)
      .sort((a, b) => b.priority - a.priority || (b.updatedAt ?? now) - (a.updatedAt ?? now))[0];
    if (!pick) {
      if (this.unanswered.size < 50 || this.unanswered.has(name)) this.unanswered.set(name, { screen, at });
      return;
    }
    this.unanswered.delete(name);
    this.waiting = true;
    setTimeout(() => {
      this.waiting = false;
      if (this.onScreen !== null || !this.calm.allowsPopup(pick.essential === true)) return;
      this.offer(pick);
    }, pick.delayMs);
  }

  /** Listen for messages to draw. Returns a function that stops listening. */
  subscribe(listener: (m: InAppMessage) => void): () => void {
    this.listeners.add(listener);
    if (this.parked) queueMicrotask(() => this.offerParked());
    return () => this.listeners.delete(listener);
  }

  async shown(m: InAppMessage) {
    if (!m.essential && !m.slot) this.calm.popupShown();
    const seen = this.history[m.id];
    this.history[m.id] = { shows: (seen?.shows ?? 0) + 1, last: this.options.now().getTime(), ...(seen?.held ? { held: true } : {}) };
    await this.options.storage.set('inapp.history', JSON.stringify(this.history));
    this.options.track('inapp.shown', { message: m.id });
  }

  clicked(m: InAppMessage, props: Record<string, string> = {}) {
    this.close('inapp.clicked', m, props);
  }

  /** Reports a tap on a button or image area without closing the message, for designs with several pages. */
  tapped(m: InAppMessage, props: Record<string, string> = {}) {
    this.options.track('inapp.clicked', { message: m.id, ...props });
  }

  /** The message left the screen after a tap was already reported. */
  release(m: InAppMessage) {
    this.free(m);
  }

  dismissed(m: InAppMessage) {
    this.close('inapp.dismissed', m);
  }

  async forget() {
    this.list = [];
    this.history = {};
    this.onScreen = null;
    this.showing = null;
    this.parked = null;
    this.unanswered.clear();
    await this.calm.forget();
    this.viewed.clear();
    await this.options.storage.remove('inapp.messages');
    await this.options.storage.remove('inapp.history');
    this.changed();
  }

  /** Called when the messages change, for what stays on screen such as a slot. Returns a function that stops it. */
  onChange(listener: () => void): () => void {
    this.changes.add(listener);
    return () => this.changes.delete(listener);
  }

  /**
   * The message that fills `slot` now: the highest priority one the person has not closed, ties going to the most
   * recently updated. It has no trigger or show limit. Held-back messages are reported once and passed over.
   */
  slotMessage(slot: string): InAppMessage | null {
    if (this.options.consented?.() === false) return null;
    const matching = this.list
      .filter((m) => m.slot === slot && m.design !== null && m.design.pages.length > 0 && (m.design.layout === 'banner' || m.design.layout === 'carousel') && !this.history[m.id]?.gone && this.calm.allowsSlot(m.essential === true))
      .sort((a, b) => b.priority - a.priority || (b.updatedAt ?? 0) - (a.updatedAt ?? 0));
    for (const m of matching) {
      if (!m.holdout) return m;
      if (!this.history[m.id]?.held) this.hold(m);
    }
    return null;
  }

  /** A slot's message came into view. */
  slotShown(m: InAppMessage) {
    const session = this.options.session?.() ?? null;
    if (this.viewed.has(m.id) && this.viewed.get(m.id) === session) return;
    this.viewed.set(m.id, session);
    this.options.track('inapp.shown', { message: m.id });
  }

  /** A slot's message was closed: it is not offered again. `tapped` when a tap was already reported. */
  slotClosed(m: InAppMessage, tapped = false) {
    const seen = this.history[m.id];
    this.history[m.id] = { shows: seen?.shows ?? 0, last: seen?.last ?? 0, gone: true };
    void this.options.storage.set('inapp.history', JSON.stringify(this.history));
    if (!tapped) this.options.track('inapp.dismissed', { message: m.id });
    this.changed();
  }

  /** Tells slots to look again, for example after consent changed. */
  changed() {
    for (const listener of this.changes) listener();
  }

  private close(name: string, m: InAppMessage, props: Record<string, string> = {}) {
    this.free(m);
    this.options.track(name, { message: m.id, ...props });
  }

  private hold(m: InAppMessage) {
    const seen = this.history[m.id];
    this.history[m.id] = { shows: seen?.shows ?? 0, last: seen?.last ?? 0, held: true };
    void this.options.storage.set('inapp.history', JSON.stringify(this.history));
    this.options.track('inapp.held', { message: m.id });
  }

  private free(m: InAppMessage) {
    if (this.onScreen !== m.id) return;
    this.onScreen = null;
    this.showing = null;
  }

  private quieten(change: () => void) {
    const was = this.calm.sensitive;
    change();
    if (was === this.calm.sensitive) return;
    const showing = this.showing;
    if (this.calm.sensitive && showing) {
      this.showing = null;
      this.onScreen = null;
      for (const listener of this.withdrawals) listener(showing);
    }
    this.changed();
  }

  private allowed(m: InAppMessage, now: number): boolean {
    if (!m.slot && !this.calm.allowsPopup(m.essential === true)) return false;
    const seen = this.history[m.id];
    if (!seen) return true;
    if (seen.shows >= m.maxShows) return false;
    return now - seen.last >= m.minHoursBetween * 3_600_000;
  }

  /**
   * Shows Edge AI help for the error the person keeps hitting, built on the device so it works offline. Each
   * kind of help shows at most once a day.
   */
  offerHelp(code: string, help: { title: string; body: string }) {
    if (this.onScreen !== null || this.waiting || this.calm.sensitive) return;
    const m: InAppMessage = {
      essential: true,
      id: `help_${code}`,
      triggerEvent: 'ui.struggle',
      triggerScreen: null,
      layout: 'banner',
      position: 'bottom',
      parts: ['title', 'body'],
      title: help.title,
      body: help.body,
      buttonLabel: null,
      actionUrl: null,
      imageUrl: null,
      delayMs: 0,
      maxShows: 1,
      minHoursBetween: 24,
      updatedAt: null,
      direct: false,
      design: null,
      priority: 50,
      holdout: false,
    };
    const seen = this.history[m.id];
    if (seen && this.options.now().getTime() - seen.last < 24 * 3_600_000) return;
    if (this.listeners.size > 0) this.offer(m);
  }

  private offerDirect() {
    if (this.onScreen !== null || this.waiting) return;
    const now = this.options.now().getTime();
    const pick = this.list.find((m) => m.direct && !m.slot && this.allowed(m, now));
    if (pick) this.offer(pick);
  }

  private offerParked() {
    const kept = this.parked;
    if (!kept || this.onScreen !== null || this.waiting || this.listeners.size === 0) return;
    this.parked = null;
    // It may have been paused or changed since.
    const m = this.list.find((x) => x.id === kept.id);
    if (m && this.allowed(m, this.options.now().getTime())) this.offer(m);
  }

  private answerRecent() {
    const now = this.options.now().getTime();
    for (const [name, e] of [...this.unanswered]) {
      if (now - e.at > ANSWER_WITHIN_MS) this.unanswered.delete(name);
      else this.match(name, e.screen, e.at);
    }
  }

  private offer(m: InAppMessage) {
    if (this.listeners.size === 0) {
      if (!this.parked || m.priority > this.parked.priority) this.parked = m;
      return;
    }
    this.onScreen = m.id;
    this.showing = m;
    for (const listener of this.listeners) listener(m);
  }
}
