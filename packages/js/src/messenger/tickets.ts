import { h } from '../chat_widget/dom.ts';
import type { MessengerSnapshot } from './data.ts';
import { listTime } from './format.ts';
import { blank } from './lists.ts';
import type { TicketItem, TicketStatus } from './types.ts';

export const TICKET_WORDS: Record<TicketStatus, string> = { open: 'Open', pending: 'Pending', resolved: 'Resolved', closed: 'Closed' };

const when = (iso: string) => new Date(iso).toLocaleString([], { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' });
const done = (s: TicketStatus) => s === 'resolved' || s === 'closed';
const badge = (s: TicketStatus) => h('span', { class: `tstatus${done(s) ? ' done' : ''}` }, TICKET_WORDS[s] ?? s);

export const ticketsList = (s: MessengerSnapshot, open: (id: string) => void, retry: () => void, more: () => void): HTMLElement => {
  if (!s.tickets) return s.ticketsFailed ? blank('Could not load your tickets', 'Check your connection and try again.', 'Try again', retry) : blank('Loading', 'One moment.');
  if (!s.tickets.length) return blank('No tickets yet', 'When the team needs to follow something up, it shows here.');
  return h(
    'div',
    { class: 'rows' },
    ...s.tickets.map((t) => h('button', { class: 'item', onclick: () => open(t.id) }, h('span', { class: 'tx' }, h('b', {}, t.subject), h('p', {}, `#${t.number} · Updated ${listTime(t.updatedAt)}`)), badge(t.status))),
    s.ticketsCursor ? h('button', { class: 'earlier', onclick: more }, 'Show more') : null,
  );
};

export const ticketBody = (t: TicketItem | null | undefined, retry: () => void, openChat: (conversationId: string) => void): HTMLElement => {
  if (t === undefined) return blank('Loading', 'One moment.');
  if (t === null) return blank('Could not load this ticket', 'Check your connection and try again.', 'Try again', retry);
  const chat = t.conversationId;
  return h(
    'div',
    { class: 'body' },
    h('h3', {}, t.subject),
    badge(t.status),
    t.dueAt ? h('p', {}, `Expected by ${when(t.dueAt)}`) : null,
    h('ol', { class: 'steps' }, ...(t.timeline ?? []).map((step) => h('li', {}, h('b', {}, step.note ?? TICKET_WORDS[step.status] ?? step.status), h('small', {}, when(step.at))))),
    chat ? h('button', { class: 'primary-btn', onclick: () => openChat(chat) }, 'Open the chat') : null,
  );
};
