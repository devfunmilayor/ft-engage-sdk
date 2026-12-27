import { parseFont } from './in_app_font.ts';
import type { DesignFont } from './in_app_font.ts';

/** A button on an inbox card. */
export interface InboxButton {
  label: string;
  link: string | null;
}

/** One message in the App Inbox. */
export interface InboxMessage {
  id: string;
  title: string;
  body: string;
  imageUrl: string | null;
  deepLink: string | null;
  createdAt: string;
  read: boolean;
  /** How the campaign asked for the title and text to be set, when it did. Draw them in your inbox screen. */
  titleFont?: DesignFont;
  bodyFont?: DesignFont;
  /** Up to two, each with where it goes. */
  buttons?: InboxButton[];
  category?: string;
  /** Kept at the top of the inbox. The messages already come in that order. */
  pinned?: boolean;
  /** Set when the campaign chose how long the message stays. */
  expiresAt?: string;
}

export interface Inbox {
  unread: number;
  messages: InboxMessage[];
}

const text = (v: unknown): string | null => (typeof v === 'string' && v.length > 0 ? v : null);

const parseButtons = (v: unknown): InboxButton[] =>
  (Array.isArray(v) ? v : []).flatMap((b) => {
    const r = (b ?? {}) as Record<string, unknown>;
    const label = text(r.label);
    return label ? [{ label, link: text(r.link) }] : [];
  }).slice(0, 2);

/** Reads the server's inbox answer, keeping only well-formed messages. */
export const parseInbox = (json: unknown): Inbox => {
  const raw = (json ?? {}) as { messages?: unknown[] };
  const messages: InboxMessage[] = [];
  for (const m of Array.isArray(raw.messages) ? raw.messages : []) {
    const r = (m ?? {}) as Record<string, unknown>;
    const id = text(r.id);
    const title = text(r.title);
    if (!id || !title) continue;
    const style = (r.style ?? {}) as Record<string, unknown>;
    const titleFont = parseFont(style.title);
    const bodyFont = parseFont(style.body);
    const buttons = parseButtons(r.buttons);
    const category = text(r.category);
    const expiresAt = text(r.expiresAt);
    const card = { ...(buttons.length ? { buttons } : {}), ...(category ? { category } : {}), ...(r.pinned === true ? { pinned: true } : {}), ...(expiresAt ? { expiresAt } : {}) };
    messages.push({ ...card, ...(titleFont ? { titleFont } : {}), ...(bodyFont ? { bodyFont } : {}), id, title, body: typeof r.body === 'string' ? r.body : '', imageUrl: text(r.imageUrl), deepLink: text(r.deepLink), createdAt: typeof r.createdAt === 'string' ? r.createdAt : '', read: r.read === true });
  }
  return { unread: messages.filter((m) => !m.read).length, messages };
};
