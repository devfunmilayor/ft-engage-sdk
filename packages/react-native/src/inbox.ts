import { useCallback, useEffect, useState } from 'react';
import type { FtEngage, Inbox, InboxMessage } from '@ft-engage/sdk';

/**
 * The App Inbox as React state: messages, unread count, and actions to refresh, mark read and remove.
 * Reading a message marks it read on the server and in the list straight away.
 */
export const useInbox = (engage: FtEngage | null) => {
  const [inbox, setInbox] = useState<Inbox>({ unread: 0, messages: [] });
  const [loading, setLoading] = useState(true);
  const refresh = useCallback(async () => {
    if (!engage) return;
    setLoading(true);
    const next = await engage.inbox();
    if (next) setInbox(next);
    setLoading(false);
  }, [engage]);
  useEffect(() => {
    void refresh();
  }, [refresh]);
  const markRead = useCallback(
    async (message: InboxMessage) => {
      if (!engage || message.read) return;
      setInbox((s) => {
        const messages = s.messages.map((m) => (m.id === message.id ? { ...m, read: true } : m));
        return { messages, unread: messages.filter((m) => !m.read).length };
      });
      await engage.markInboxRead([message.id]);
    },
    [engage],
  );
  const remove = useCallback(
    async (message: InboxMessage) => {
      if (!engage) return;
      setInbox((s) => {
        const messages = s.messages.filter((m) => m.id !== message.id);
        return { messages, unread: messages.filter((m) => !m.read).length };
      });
      await engage.removeFromInbox([message.id]);
    },
    [engage],
  );
  return { ...inbox, loading, refresh, markRead, remove };
};
