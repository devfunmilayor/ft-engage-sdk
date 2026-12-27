import type { KeyValueStorage } from './storage.ts';

const FAILED = ['payment.failed', 'payment_failed', 'checkout.payment_failed'];
const PAID = ['payment.succeeded', 'payment.completed', 'payment_succeeded', 'checkout.completed'];
const DAY_MS = 24 * 3_600_000;
const KEY = 'inapp.calm';

/**
 * Keeps to the console's attention limits on the device, also offline: the daily pop-up limit, screens where
 * nothing shows, and promotions held after a failed payment.
 */
export class InAppCalm {
  appScreens = new Set<string>();
  screen: string | null = null;
  private cap: number | null = null;
  private holdMs: number | null = null;
  private marked = new Set<string>();
  private popups: number[] = [];
  private failedAt: number | null = null;
  private readonly storage: KeyValueStorage;
  private readonly now: () => Date;

  constructor(storage: KeyValueStorage, now: () => Date) {
    this.storage = storage;
    this.now = now;
  }

  get sensitive(): boolean {
    return this.screen !== null && (this.marked.has(this.screen) || this.appScreens.has(this.screen));
  }

  get held(): boolean {
    return this.holdMs !== null && this.failedAt !== null && this.now().getTime() - this.failedAt < this.holdMs;
  }

  allowsPopup(essential: boolean): boolean {
    if (this.sensitive) return false;
    if (essential) return true;
    const since = this.now().getTime() - DAY_MS;
    return !this.held && (this.cap === null || this.popups.filter((t) => t > since).length < this.cap);
  }

  allowsSlot(essential: boolean): boolean {
    return !this.sensitive && (essential || !this.held);
  }

  /** The rules that came with the feed. A feed without them lifts them. */
  read(feed: string | null) {
    let rules: Record<string, unknown> = {};
    try {
      rules = (JSON.parse(feed ?? '{}') as { calm?: Record<string, unknown> }).calm ?? {};
    } catch {
      rules = {};
    }
    const positive = (v: unknown): number | null => (typeof v === 'number' && Number.isInteger(v) && v > 0 ? v : null);
    const hours = positive(rules.paymentHoldHours);
    this.cap = positive(rules.popupDailyCap);
    this.holdMs = hours === null ? null : hours * 3_600_000;
    this.marked = new Set(Array.isArray(rules.sensitiveScreens) ? rules.sensitiveScreens.filter((s): s is string => typeof s === 'string') : []);
  }

  async load() {
    try {
      const saved = JSON.parse((await this.storage.get(KEY)) ?? '{}') as { popups?: number[]; failedAt?: number | null };
      this.popups = Array.isArray(saved.popups) ? saved.popups.filter((t) => typeof t === 'number') : [];
      this.failedAt = typeof saved.failedAt === 'number' ? saved.failedAt : null;
    } catch {
      this.popups = [];
      this.failedAt = null;
    }
  }

  /** True when `event` started or ended a hold. */
  note(event: string): boolean {
    if (FAILED.includes(event)) {
      this.paymentFailed();
      return true;
    }
    if (!PAID.includes(event) || this.failedAt === null) return false;
    this.failedAt = null;
    this.save();
    return true;
  }

  paymentFailed() {
    this.failedAt = this.now().getTime();
    this.save();
  }

  popupShown() {
    const now = this.now().getTime();
    this.popups = [...this.popups.filter((t) => t > now - DAY_MS), now];
    this.save();
  }

  async forget() {
    this.read(null);
    this.popups = [];
    this.failedAt = null;
    await this.storage.remove(KEY);
  }

  private save() {
    void this.storage.set(KEY, JSON.stringify({ popups: this.popups, failedAt: this.failedAt }));
  }
}
