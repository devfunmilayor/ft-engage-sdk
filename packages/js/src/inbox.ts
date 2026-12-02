/** One message in the App Inbox. */
export interface InboxMessage {
  id: string;
  title: string;
  body: string;
  imageUrl: string | null;
  deepLink: string | null;
  createdAt: string;
  read: boolean;
}

export interface Inbox {
  unread: number;
  messages: InboxMessage[];
}

const text = (v: unknown): string | null => (typeof v === 'string' && v.length > 0 ? v : null);

/** Reads the server's inbox answer, keeping only well-formed messages. */
export const parseInbox = (json: unknown): Inbox => {
  const raw = (json ?? {}) as { messages?: unknown[] };
  const messages: InboxMessage[] = [];
  for (const m of Array.isArray(raw.messages) ? raw.messages : []) {
    const r = (m ?? {}) as Record<string, unknown>;
    const id = text(r.id);
    const title = text(r.title);
    if (!id || !title) continue;
    messages.push({ id, title, body: typeof r.body === 'string' ? r.body : '', imageUrl: text(r.imageUrl), deepLink: text(r.deepLink), createdAt: typeof r.createdAt === 'string' ? r.createdAt : '', read: r.read === true });
  }
  return { unread: messages.filter((m) => !m.read).length, messages };
};
