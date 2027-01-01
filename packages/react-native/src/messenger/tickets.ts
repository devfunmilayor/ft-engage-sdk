import { createElement as h, useEffect, useState } from 'react';
import { ScrollView, View } from 'react-native';
import { listTime } from '@ft-engage/sdk';
import type { MessengerData, MessengerSnapshot, TicketItem, TicketStatus } from '@ft-engage/sdk';
import { SkeletonRows, backHeader, blank, box, button, tap, txt } from './parts.ts';
import type { Colors } from './parts.ts';

const WORDS: Record<TicketStatus, string> = { open: 'Open', pending: 'Pending', resolved: 'Resolved', closed: 'Closed' };

const when = (iso: string) => new Date(iso).toLocaleString([], { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' });

const badge = (c: Colors, status: TicketStatus) => {
  const done = status === 'resolved' || status === 'closed';
  return txt(WORDS[status] ?? status, { alignSelf: 'flex-start', color: done ? c.muted : c.accentText, backgroundColor: done ? c.alt : c.soft, fontSize: 12.5, fontWeight: '600', paddingHorizontal: 9, paddingVertical: 2, borderRadius: 10, overflow: 'hidden' });
};

export const ticketsView = (c: Colors, s: MessengerSnapshot, back: () => void, open: (id: string) => void, retry: () => void, more: () => void) =>
  box(
    { flex: 1 },
    backHeader(c, 'Your tickets', back),
    h(
      ScrollView,
      { style: { flex: 1 } },
      !s.tickets
        ? s.ticketsFailed
          ? blank(c, 'Could not load your tickets', 'Check your connection and try again.', 'Try again', retry)
          : h(SkeletonRows, { c, rows: 4 })
        : s.tickets.length === 0
          ? blank(c, 'No tickets yet', 'When the team needs to follow something up, it shows here.')
          : s.tickets.map((t) =>
              h(
                View,
                { key: t.id },
                tap(
                  `${t.subject}, ${WORDS[t.status] ?? t.status}, ticket ${t.number}`,
                  () => open(t.id),
                  { flexDirection: 'row', alignItems: 'center', gap: 12, paddingHorizontal: 16, paddingVertical: 12, minHeight: 56 },
                  box({ flex: 1 }, txt(t.subject, { color: c.ink, fontSize: 16, fontWeight: '600' }, { numberOfLines: 2 }), txt(`#${t.number} · Updated ${listTime(t.updatedAt)}`, { color: c.muted, fontSize: 13 })),
                  badge(c, t.status),
                ),
              ),
            ),
      s.tickets && s.ticketsCursor ? button(c, 'Show more', more, true, { margin: 16 }) : null,
    ),
  );

export const TicketView = ({ c, data, id, changed, back, openChat }: { c: Colors; data: MessengerData; id: string; changed: number; back: () => void; openChat: (conversationId: string) => void }) => {
  /** Undefined while loading, null when it could not be read. */
  const [ticket, setTicket] = useState<TicketItem | null | undefined>(undefined);
  const [tries, setTries] = useState(0);
  useEffect(() => {
    let live = true;
    void data.ticket(id).then((found) => live && setTicket((before) => found ?? before ?? null));
    return () => {
      live = false;
    };
  }, [id, changed, tries]);
  const chat = ticket?.conversationId;
  return box(
    { flex: 1 },
    backHeader(c, ticket ? `Ticket #${ticket.number}` : 'Ticket', back),
    h(
      ScrollView,
      { style: { flex: 1 } },
      ticket === undefined
        ? h(SkeletonRows, { c, rows: 3 })
        : ticket === null
          ? blank(c, 'Could not load this ticket', 'Check your connection and try again.', 'Try again', () => {
              setTicket(undefined);
              setTries((n) => n + 1);
            })
          : box(
              { padding: 16, gap: 12 },
              txt(ticket.subject, { color: c.ink, fontSize: 20, fontWeight: '700' }, { accessibilityRole: 'header' }),
              badge(c, ticket.status),
              ticket.dueAt ? txt(`Expected by ${when(ticket.dueAt)}`, { color: c.muted, fontSize: 14 }) : null,
              ...(ticket.timeline ?? []).map((step, i) =>
                h(
                  View,
                  { key: `${step.at}-${i}`, style: { borderLeftWidth: 2, borderLeftColor: c.accent, paddingLeft: 12 } },
                  txt(step.note ?? WORDS[step.status] ?? step.status, { color: c.ink, fontSize: 15, fontWeight: '600' }),
                  txt(when(step.at), { color: c.muted, fontSize: 12.5 }),
                ),
              ),
              chat ? button(c, 'Open the chat', () => openChat(chat)) : null,
            ),
    ),
  );
};
