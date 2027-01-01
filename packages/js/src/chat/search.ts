import type { ChatMessage } from './types.ts';

const needle = (query: string) => new RegExp(query.trim().replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), 'gi');

/**
 * The messages of an open chat that hold `query`, in their words or a file's name. Deleted messages and system lines
 * are never matched.
 */
export const searchMessages = (messages: ChatMessage[], query: string): ChatMessage[] => {
  if (!query.trim()) return messages;
  const re = needle(query);
  const has = (text: string) => text.search(re) >= 0;
  return messages.filter((m) => !m.deleted && m.kind !== 'system' && m.kind !== 'rating' && (has(m.body) || has(m.attachment?.name ?? '')));
};

/** `text` cut into pieces, saying which ones match `query`. */
export const markMatches = (text: string, query: string): Array<{ text: string; match: boolean }> => {
  if (!query.trim()) return [{ text, match: false }];
  const out: Array<{ text: string; match: boolean }> = [];
  let from = 0;
  for (const m of text.matchAll(needle(query))) {
    if (m.index > from) out.push({ text: text.slice(from, m.index), match: false });
    out.push({ text: m[0], match: true });
    from = m.index + m[0].length;
  }
  if (from < text.length) out.push({ text: text.slice(from), match: false });
  return out;
};
