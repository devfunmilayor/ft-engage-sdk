import { createElement as h, useEffect, useState } from 'react';
import { Image, ScrollView, TextInput, View } from 'react-native';
import { callLine, historyLine, listTime } from '@ft-engage/sdk';
import type { CallFilter, CallItem, HelpArticle, HelpSource, HistoryItem, InboxMessage, MessengerSnapshot } from '@ft-engage/sdk';
import { SkeletonRows, avatar, backHeader, badge, blank, box, button, chips, header, tap, txt } from './parts.ts';
import type { Colors, Node } from './parts.ts';

const scroll = (...children: Node[]) => h(ScrollView, { style: { flex: 1 }, keyboardShouldPersistTaps: 'handled' }, ...children);
const row = { flexDirection: 'row', alignItems: 'center', gap: 12, paddingHorizontal: 16, paddingVertical: 12 } as const;

export const searchField = (c: Colors, value: string, hint: string, change: (v: string) => void, search: (v: string) => void) =>
  h(TextInput, {
    value,
    placeholder: hint,
    placeholderTextColor: c.muted,
    accessibilityLabel: hint,
    returnKeyType: 'search',
    onChangeText: change,
    onSubmitEditing: () => search(value.trim()),
    style: { marginHorizontal: 16, marginVertical: 4, minHeight: 44, borderRadius: 10, backgroundColor: c.alt, color: c.ink, paddingHorizontal: 14, fontSize: 16 },
  });

const FILTERS = ['All', 'Unread', 'Open', 'Resolved'];

export const chatMatches = (item: HistoryItem, filter: number) => (filter === 1 ? item.unread > 0 : filter === 2 ? item.state !== 'ended' : filter === 3 ? item.state === 'ended' : true);

/** Pinned chats first, with a heading over each of the two groups. */
export const pinnedFirst = (rows: HistoryItem[], pins: string[]): Array<[HistoryItem, string | null]> => {
  const pinned = rows.filter((r) => pins.includes(r.id));
  if (!pinned.length) return rows.map((r) => [r, null]);
  const rest = rows.filter((r) => !pins.includes(r.id));
  return [...pinned.map((r, i): [HistoryItem, string | null] => [r, i ? null : 'Pinned']), ...rest.map((r, i): [HistoryItem, string | null] => [r, i ? null : 'Recent'])];
};

export const ChatsTab = (p: {
  c: Colors;
  s: MessengerSnapshot;
  rows: HistoryItem[] | null;
  onClose?: () => void;
  open: (id: string) => void;
  newChat: () => void;
  replay: () => void;
  search: (q: string) => void;
  more: () => void;
  mark: (name: string) => (node: unknown) => void;
  retry?: () => void;
  /** Opens the person's tickets; null while the company has tickets off. */
  tickets?: (() => void) | null;
}) => {
  const { c, s } = p;
  const [filter, setFilter] = useState(0);
  const [query, setQuery] = useState(s.query);
  const shown = (p.rows ?? []).filter((r) => chatMatches(r, filter));
  return box(
    { flex: 1 },
    header(
      c,
      'Chats',
      p.onClose,
      tap('Replay the tour', p.replay, { width: 44, height: 44, alignItems: 'center', justifyContent: 'center' }, txt('?', { color: c.ink, fontSize: 18, fontWeight: '700' })),
      h(View, { ref: p.mark('newChat'), collapsable: false }, tap('New chat', p.newChat, { width: 44, height: 44, borderRadius: 10, backgroundColor: c.accent, alignItems: 'center', justifyContent: 'center' }, txt('＋', { color: c.onAccent, fontSize: 22 }))),
    ),
    s.features.history
      ? h(View, { ref: p.mark('history'), collapsable: false }, searchField(c, query, 'Search messages and people', (v) => {
          setQuery(v);
          if (!v) p.search('');
        }, p.search))
      : null,
    p.tickets
      ? tap('Your tickets', p.tickets, { flexDirection: 'row', alignItems: 'center', minHeight: 44, marginHorizontal: 16, marginTop: 4, paddingHorizontal: 14, borderRadius: 10, borderWidth: 1, borderColor: c.line }, txt('Your tickets', { flex: 1, color: c.ink, fontSize: 15, fontWeight: '600' }), txt('›', { color: c.muted, fontSize: 20 }))
      : null,
    chips(c, FILTERS, filter, setFilter),
    scroll(
      p.rows === null && (s.status === 'loading' || s.status === 'ready')
        ? h(SkeletonRows, { c })
        : p.rows === null && s.status === 'offline' && p.retry
          ? blank(c, 'Chats could not be loaded', 'Check your connection and try again.', 'Try again', p.retry)
          : shown.length === 0 && ((p.rows ?? []).length > 0 || s.query)
          ? blank(c, 'Nothing found', 'Try another word or filter.')
          : shown.length === 0
            ? blank(c, 'No chats yet', 'Ask us anything. Your messages stay here.', 'Start a chat', p.newChat)
            : pinnedFirst(shown, s.pins).map(([item, label]) =>
                h(
                  View,
                  { key: item.id },
                  label ? txt(label, { color: c.muted, fontSize: 12.5, fontWeight: '600', paddingHorizontal: 16, paddingTop: 8 }, { accessibilityRole: 'header' }) : null,
                  tap(
                    `${item.title ?? item.agentName ?? 'Ask anything'}${item.unread ? `, ${item.unread} unread` : ''}`,
                    () => p.open(item.id),
                    row,
                    avatar(c, item.agentName ?? s.theme?.teamName, item.agentAvatarUrl, 48, item.agentOnline),
                    box(
                      { flex: 1 },
                      txt(item.title ?? item.agentName ?? 'Ask anything', { color: c.ink, fontSize: 16, fontWeight: item.unread ? '700' : '600' }, { numberOfLines: 1 }),
                      txt(historyLine(item), { color: item.unread ? c.ink : c.muted, fontSize: 14 }, { numberOfLines: 1 }),
                    ),
                    box(
                      { alignItems: 'flex-end', gap: 4 },
                      txt(item.lastMessageAt ? listTime(item.lastMessageAt) : '', { color: item.unread ? c.accentText : c.muted, fontSize: 12.5 }),
                      item.unread ? badge(item.unread, c.accent, c.onAccent) : item.state === 'ended' ? txt('Ended', { color: c.muted, fontSize: 11.5, fontWeight: '600', backgroundColor: c.alt, paddingHorizontal: 8, paddingVertical: 2, borderRadius: 6 }) : null,
                    ),
                  ),
                ),
              ),
      s.features.history && s.historyCursor && shown.length ? button(c, 'Show older chats', p.more, true, { margin: 16 }) : null,
    ),
  );
};

const FILTER_KEYS: CallFilter[] = ['all', 'missed', 'received', 'dialled'];
const arrow = (c: Colors, call: CallItem) => txt(call.direction === 'missed' ? '✕' : call.direction === 'dialled' ? '↗' : '↙', { color: call.direction === 'missed' ? c.red : c.muted, fontSize: 13 }, { accessibilityElementsHidden: true });
const callName = (call: CallItem) => call.agentName ?? 'Support line';

export const callsTab = (c: Colors, s: MessengerSnapshot, onClose: (() => void) | undefined, filter: (f: CallFilter) => void, more: () => void, call: ((conversationId: string) => void) | null, open: (c: CallItem) => void) => {
  const keys = FILTER_KEYS.filter((k) => k !== 'dialled' || s.features.customerCalls);
  return box(
    { flex: 1 },
    header(c, 'Calls', onClose),
    chips(c, keys.map((k) => k[0]!.toUpperCase() + k.slice(1)), keys.indexOf(s.filter), (i) => filter(keys[i]!)),
    scroll(
      s.calls === null
        ? h(SkeletonRows, { c })
        : s.calls.length === 0
          ? blank(c, 'No calls yet', 'Calls with the team show here.')
          : s.calls.map((item) =>
              h(
                View,
                { key: item.id, style: { flexDirection: 'row', alignItems: 'center' } },
                tap(
                  `${callName(item)}, ${callLine(item)}`,
                  () => open(item),
                  { ...row, flex: 1 },
                  avatar(c, callName(item), null),
                  box(
                    { flex: 1 },
                    txt(callName(item), { color: item.direction === 'missed' ? c.red : c.ink, fontWeight: '600', fontSize: 16 }, { numberOfLines: 1 }),
                    box({ flexDirection: 'row', gap: 4 }, arrow(c, item), txt(callLine(item), { color: c.muted, fontSize: 13.5 })),
                  ),
                  txt(listTime(item.startedAt), { color: c.muted, fontSize: 12.5 }),
                ),
                call ? tap('Call back', () => call(item.conversationId), { width: 52, height: 44, alignItems: 'center', justifyContent: 'center' }, txt('✆', { color: c.accentText, fontSize: 22 })) : null,
              ),
            ),
      s.callsCursor ? button(c, 'Show older calls', more, true, { margin: 16 }) : null,
    ),
  );
};

export const callDetail = (c: Colors, call: CallItem, back: () => void, dial: (() => void) | null, openChat: () => void) =>
  box(
    { flex: 1 },
    backHeader(c, 'Call details', back),
    box(
      { alignItems: 'center', gap: 10, padding: 24 },
      avatar(c, callName(call), null, 80),
      txt(callName(call), { color: c.ink, fontSize: 20, fontWeight: '700' }),
      box({ flexDirection: 'row', gap: 6 }, arrow(c, call), txt(callLine(call), { color: c.muted })),
      txt([listTime(call.startedAt), call.chatTitle].filter(Boolean).join(' · '), { color: c.muted, fontSize: 13 }),
      dial ? button(c, 'Call back', dial, false, { alignSelf: 'stretch' }) : null,
      button(c, 'Open the chat', openChat, true, { alignSelf: 'stretch' }),
    ),
  );

const picture = (url: string | null | undefined, height: number) => (url && url.startsWith('https://') ? h(Image, { source: { uri: url }, resizeMode: 'cover', style: { height, alignSelf: 'stretch' } }) : null);

export const updatesTab = (c: Colors, s: MessengerSnapshot, onClose: (() => void) | undefined, readAll: (ids: string[]) => void, open: (m: InboxMessage) => void) => {
  const unread = (s.inbox ?? []).filter((m) => !m.read).map((m) => m.id);
  return box(
    { flex: 1 },
    header(c, 'Updates', onClose, unread.length ? tap('Mark all read', () => readAll(unread), { minHeight: 44, justifyContent: 'center' }, txt('Mark all read', { color: c.accentText })) : null),
    scroll(
      s.inboxSignIn
        ? blank(c, 'Sign in to see updates', 'Updates are kept for signed in customers.')
        : s.inbox === null
          ? h(SkeletonRows, { c, rows: 4 })
          : s.inbox.length === 0
            ? blank(c, 'Nothing new', 'News from us lands here.')
            : s.inbox.map((m) =>
                h(
                  View,
                  { key: m.id, style: { marginHorizontal: 16, marginVertical: 6 } },
                  tap(
                    m.title,
                    () => open(m),
                    { borderWidth: 1, borderColor: c.line, borderRadius: 14, overflow: 'hidden' },
                    picture(m.imageUrl, 140),
                    box(
                      { padding: 14, gap: 4 },
                      box(
                        { flexDirection: 'row', alignItems: 'center', gap: 8 },
                        m.read ? null : h(View, { accessibilityLabel: 'Unread', style: { width: 9, height: 9, borderRadius: 5, backgroundColor: c.accent } }),
                        txt(m.title, { flex: 1, color: c.ink, fontSize: 15.5, fontWeight: m.read ? '600' : '700' }),
                        txt(m.createdAt ? listTime(String(m.createdAt)) : '', { color: c.muted, fontSize: 12 }),
                      ),
                      m.body ? txt(m.body, { color: c.muted, fontSize: 14 }, { numberOfLines: 2 }) : null,
                    ),
                  ),
                ),
              ),
    ),
  );
};

export const updateDetail = (c: Colors, m: InboxMessage | undefined, back: () => void, open: (m: InboxMessage, link: string | null) => void) =>
  box(
    { flex: 1 },
    backHeader(c, 'Updates', back),
    m
      ? scroll(
          picture(m.imageUrl, 200),
          box(
            { padding: 16, gap: 12 },
            txt(m.title, { color: c.ink, fontSize: 22, fontWeight: '700' }),
            txt(m.body, { color: c.ink, fontSize: 16 }),
            ...(m.buttons ?? []).map((b, i) => h(View, { key: b.label }, button(c, b.label, () => open(m, b.link ?? null), i > 0))),
            !(m.buttons ?? []).length && m.deepLink ? button(c, 'Open', () => open(m, m.deepLink ?? null)) : null,
          ),
        )
      : blank(c, 'This update has gone', 'It may have expired.'),
  );

export const HelpTab = ({ c, help, onClose, open, chat }: { c: Colors; help: HelpSource | undefined; onClose?: () => void; open: (a: HelpArticle) => void; chat: (() => void) | null }) => {
  const [query, setQuery] = useState('');
  const [articles, setArticles] = useState<HelpArticle[] | null>(null);
  const find = (q: string) => void (help?.search(q) ?? Promise.resolve([])).then(setArticles, () => setArticles([]));
  useEffect(() => find(''), [help]);
  return box(
    { flex: 1 },
    header(c, 'How can we help?', onClose),
    searchField(c, query, 'Search help articles', setQuery, find),
    scroll(
      articles === null
        ? h(SkeletonRows, { c, rows: 4 })
        : articles.length === 0
          ? blank(c, 'No articles found', 'Try other words, or ask us.')
          : articles.map((a) => h(View, { key: a.id }, tap(a.title, () => open(a), { paddingHorizontal: 16, paddingVertical: 12 }, txt(a.title, { color: c.ink, fontWeight: '600' }), a.topic ? txt(a.topic, { color: c.muted, fontSize: 13 }) : null))),
    ),
    chat ? button(c, 'Chat with us', chat, true, { margin: 16 }) : null,
  );
};

export const topicsView = (c: Colors, topics: ReadonlyArray<{ id: string; title: string; hint?: string }>, back: () => void, start: (topic?: { id: string; title: string }) => void) =>
  box(
    { flex: 1 },
    backHeader(c, 'What is it about?', back),
    scroll(
      [
        ...topics.map((t) => h(View, { key: t.id }, tap(t.title, () => start(t), { paddingHorizontal: 16, paddingVertical: 12 }, txt(t.title, { color: c.ink, fontWeight: '600' }), t.hint ? txt(t.hint, { color: c.muted, fontSize: 13 }) : null))),
        h(View, { key: 'other' }, tap('Something else', () => start(), { paddingHorizontal: 16, paddingVertical: 12 }, txt('Something else', { color: c.ink, fontWeight: '600' }))),
      ],
    ),
  );

export const ArticleView = ({ c, article, back, help, chat }: { c: Colors; article: HelpArticle; back: () => void; help: HelpSource | undefined; chat: (() => void) | null }) => {
  const [answered, setAnswered] = useState<boolean | null>(null);
  const answer = (yes: boolean) => {
    setAnswered(yes);
    help?.helpful?.(article.id, yes);
  };
  return box(
    { flex: 1 },
    backHeader(c, article.topic || 'Help', back),
    scroll(
      box(
        { padding: 16, gap: 12 },
        txt(article.title, { color: c.ink, fontSize: 22, fontWeight: '700' }),
        article.summary ? txt(article.summary, { color: c.ink, fontSize: 16 }) : null,
        ...(article.body ?? []).map((line, i) => h(View, { key: `body-${i}` }, txt(line, { color: c.ink, fontSize: 16 }))),
        ...article.steps.map((step, i) => h(View, { key: i }, txt(`${i + 1}. ${step}`, { color: c.ink, fontSize: 16 }))),
        txt(answered === true ? 'Thank you.' : 'Did this answer it?', { color: c.muted }),
        answered === null ? box({ flexDirection: 'row', gap: 10 }, button(c, 'Yes', () => answer(true), false, { flex: 1 }), button(c, 'No', () => answer(false), true, { flex: 1 })) : null,
        answered === false && chat ? button(c, 'Chat with us', chat) : null,
      ),
    ),
  );
};
