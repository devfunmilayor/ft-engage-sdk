import type { Inbox, InboxMessage } from './inbox.ts';

/** What an inbox store holds: the messages, the unread count, and whether a refresh is under way. */
export interface InboxState extends Inbox {
  loading: boolean;
}

interface InboxSource {
  inbox(): Promise<Inbox | null>;
  markInboxRead(ids: string[]): Promise<boolean>;
  removeFromInbox(ids: string[]): Promise<boolean>;
}

/**
 * The App Inbox as a store that any UI can follow. In React, pass `subscribe` and `getSnapshot` to
 * `useSyncExternalStore`; elsewhere, call `subscribe` with a function that redraws. The snapshot is a new
 * object on every change. Reading or removing a message updates the list straight away, then tells the server.
 */
export const createInboxStore = (engage: InboxSource) => {
  let state: InboxState = { unread: 0, messages: [], loading: false };
  const listeners = new Set<() => void>();
  const set = (next: Partial<InboxState>) => {
    const merged = { ...state, ...next };
    state = { ...merged, unread: merged.messages.filter((m) => !m.read).length };
    listeners.forEach((listener) => listener());
  };
  const refresh = async () => {
    set({ loading: true });
    const next = await engage.inbox().catch(() => null);
    set(next ? { ...next, loading: false } : { loading: false });
  };
  return {
    subscribe(listener: () => void): () => void {
      listeners.add(listener);
      return () => listeners.delete(listener);
    },
    getSnapshot: (): InboxState => state,
    refresh,
    async markRead(message: InboxMessage) {
      if (message.read) return;
      set({ messages: state.messages.map((m) => (m.id === message.id ? { ...m, read: true } : m)) });
      await engage.markInboxRead([message.id]);
    },
    async remove(message: InboxMessage) {
      set({ messages: state.messages.filter((m) => m.id !== message.id) });
      await engage.removeFromInbox([message.id]);
    },
  };
};

export type InboxStore = ReturnType<typeof createInboxStore>;
