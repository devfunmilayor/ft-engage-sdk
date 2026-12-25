import type { KeyValueStorage } from './storage.ts';

export const DEVICE_SECRET_HEADER = 'x-engage-device-secret';
const KEY = 'device.secret';

const fresh = () => Array.from(globalThis.crypto.getRandomValues(new Uint8Array(32)), (b) => b.toString(16).padStart(2, '0')).join('');

/** The secret already kept, without making one: for a chat that was handed someone else's install id. */
export const storedDeviceSecret = async (storage: KeyValueStorage): Promise<string | undefined> => (await storage.get(KEY)) ?? undefined;

type Locks = { request<T>(name: string, run: () => Promise<T>): Promise<T> };

/**
 * A secret only this device holds, made on first use and kept beside the install id. The public key and the install id
 * are both readable by others, so the server asks for this before it shows the device's chat. Tabs that start together
 * take turns, so they all keep the same one.
 */
export const deviceSecret = (storage: KeyValueStorage): Promise<string> => {
  const keep = async () => {
    const kept = await storage.get(KEY);
    if (kept) return kept;
    const made = fresh();
    await storage.set(KEY, made);
    return (await storage.get(KEY)) ?? made;
  };
  const locks = (globalThis as { navigator?: { locks?: Locks } }).navigator?.locks;
  return locks?.request ? locks.request('ft_engage.device_secret', keep).catch(keep) : keep();
};
