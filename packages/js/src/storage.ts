export interface KeyValueStorage {
  get(key: string): Promise<string | null>;
  set(key: string, value: string): Promise<void>;
  remove(key: string): Promise<void>;
}

export class MemoryStorage implements KeyValueStorage {
  private readonly values = new Map<string, string>();

  async get(key: string) {
    return this.values.get(key) ?? null;
  }

  async set(key: string, value: string) {
    this.values.set(key, value);
  }

  async remove(key: string) {
    this.values.delete(key);
  }
}

export const browserStorage = (prefix = 'ft_engage.'): KeyValueStorage => ({
  async get(key) {
    return globalThis.localStorage?.getItem(prefix + key) ?? null;
  },
  async set(key, value) {
    globalThis.localStorage?.setItem(prefix + key, value);
  },
  async remove(key) {
    globalThis.localStorage?.removeItem(prefix + key);
  },
});
