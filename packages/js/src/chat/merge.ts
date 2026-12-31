import type { ChatMessage } from './types.ts';

/** Merges messages by id, swapping a pending copy for the stored one with the same clientId; stored first by seq. */
export const mergeMessages = (a: ChatMessage[], b: ChatMessage[]): ChatMessage[] => {
  const stored = new Map<string, ChatMessage>();
  const pending = new Map<string, ChatMessage>();
  for (const m of [...a, ...b]) {
    if (m.pending || m.failed) {
      if (m.clientId) pending.set(m.clientId, m);
    } else {
      stored.set(m.id, m);
    }
  }
  for (const m of stored.values()) if (m.clientId) pending.delete(m.clientId);
  return [...[...stored.values()].sort((x, y) => x.seq - y.seq), ...[...pending.values()].sort((x, y) => x.at.localeCompare(y.at))];
};

export const newClientId = (): string => {
  const bytes = new Uint8Array(15);
  globalThis.crypto?.getRandomValues?.(bytes);
  return Array.from(bytes, (b, i) => (b || Math.floor(Math.random() * 256) + i).toString(36).padStart(2, '0').slice(-2)).join('');
};
