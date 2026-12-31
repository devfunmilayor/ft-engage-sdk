import type { KeyValueStorage } from './storage.ts';

export const SCREEN_SETTINGS_PATH = '/v1/sdk/settings';
const STORAGE_KEY = 'screen.strict';
const RETRY_AFTER_MS = 30_000;
const REFRESH_AFTER_MS = 3_600_000;

export const readScreenSettings = (body: string): boolean | null => {
  try {
    const value = (JSON.parse(body) as { strictMasking?: unknown } | null)?.strictMasking;
    return typeof value === 'boolean' ? value : null;
  } catch {
    return null;
  }
};

export class ScreenRules {
  private value: boolean | null = null;
  private asked: number | null = null;
  private asking = false;
  private missing = false;
  wanted = false;

  get known() {
    return this.value !== null;
  }

  get strict() {
    return this.value ?? true;
  }

  async load(storage: KeyValueStorage) {
    const kept = await storage.get(STORAGE_KEY);
    if (kept !== null) this.value = kept !== 'off';
  }

  async refresh(now: number, storage: KeyValueStorage, ask: () => Promise<{ status: number; text?: () => Promise<string> }>) {
    if (this.asking || this.missing) return;
    if (this.asked !== null && now - this.asked < (this.known ? REFRESH_AFTER_MS : RETRY_AFTER_MS)) return;
    this.asking = true;
    this.asked = now;
    try {
      const response = await ask();
      this.missing = response.status === 404;
      const value = response.status === 200 && response.text ? readScreenSettings(await response.text()) : null;
      if (value === null) return;
      this.value = value;
      await storage.set(STORAGE_KEY, value ? 'on' : 'off');
    } catch {
      return;
    } finally {
      this.asking = false;
    }
  }
}
