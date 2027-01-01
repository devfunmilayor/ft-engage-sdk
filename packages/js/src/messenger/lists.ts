import { h } from '../chat_widget/dom.ts';
import { safeUrl } from '../chat_widget/render.ts';
import type { InboxMessage } from '../inbox.ts';
import type { MessengerSnapshot } from './data.ts';
import { callLine, historyLine, listTime } from './format.ts';
import type { CallFilter, CallItem, HelpArticle, HistoryItem } from './types.ts';

export type ChatFilter = 'all' | 'unread' | 'open' | 'resolved';

export const blank = (title: string, text: string, action?: string, onAction?: () => void) => h('div', { class: 'blank' }, h('b', {}, title), h('p', {}, text), action ? h('button', { class: 'primary-btn', onclick: onAction }, action) : null);

export const chips = <T extends string>(values: Array<[T, string]>, selected: T, pick: (v: T) => void) => h('div', { class: 'chips' }, ...values.map(([v, label]) => h('button', { 'aria-pressed': String(v === selected), onclick: () => pick(v) }, label)));

const avatar = (name: string, online = false) => h('span', { class: `av${online ? ' on' : ''}`, 'aria-hidden': 'true' }, (name[0] ?? '?').toUpperCase());

export const chatMatches = (c: HistoryItem, f: ChatFilter) => (f === 'all' ? true : f === 'unread' ? c.unread > 0 : f === 'open' ? c.state !== 'ended' : c.state === 'ended');

export const chatRows = (rows: HistoryItem[], current: string | null, open: (id: string) => void, pins: string[] = []) => {
  const pinned = rows.filter((r) => pins.includes(r.id));
  const rest = rows.filter((r) => !pins.includes(r.id));
  const group = (label: string) => h('div', { class: 'group', role: 'heading', 'aria-level': '3' }, label);
  const item = (c: HistoryItem) => {
      const title = c.title ?? c.agentName ?? 'Ask anything';
      return h(
        'button',
        { class: 'item', 'aria-current': String(c.id === current), onclick: () => open(c.id) },
        avatar(c.agentName ?? title, c.agentOnline === true),
        h('span', { class: 'tx' }, h('b', {}, title), h('p', {}, historyLine(c))),
        h('span', { class: 'side' }, listTime(c.lastMessageAt), c.unread ? h('span', { class: 'badge' }, String(c.unread)) : c.state === 'ended' ? h('span', {}, 'Ended') : null),
      );
  };
  return h('div', { class: 'rows' }, ...(pinned.length ? [group('Pinned'), ...pinned.map(item), ...(rest.length ? [group('Recent')] : [])] : []), ...rest.map(item));
};

export const callsView = (s: MessengerSnapshot, filter: (f: CallFilter) => void, call: ((conversationId: string | null) => void) | null, open: (id: string) => void) => {
  const filters: Array<[CallFilter, string]> = [['all', 'All'], ['missed', 'Missed'], ['received', 'Received']];
  if (s.features.customerCalls) filters.push(['dialled', 'Dialled']);
  const row = (c: CallItem) =>
    h(
      'div',
      { class: `item${c.direction === 'missed' ? ' missed' : ''}` },
      avatar(c.agentName ?? 'S'),
      h('button', { class: 'tx', onclick: () => open(c.conversationId) }, h('b', {}, c.agentName ?? 'Support line'), h('p', {}, callLine(c))),
      h('span', { class: 'side' }, listTime(c.startedAt)),
      call ? h('button', { class: 'back-call', 'aria-label': 'Call back', onclick: () => call(c.conversationId) }, 'Call') : null,
    );
  return [
    call ? h('button', { class: 'primary-btn call-us', style: 'margin:0 14px 8px', onclick: () => call(null) }, 'Call us') : null,
    chips(filters, s.filter, filter),
    !s.calls ? blank('Loading', 'One moment.') : !s.calls.length ? blank('No calls yet', 'Calls with our team show up here.') : h('div', { class: 'rows' }, ...s.calls.map(row)),
  ];
};

export const updatesView = (s: MessengerSnapshot, open: (m: InboxMessage) => void) => {
  if (!s.inbox) return blank('Loading', 'One moment.');
  if (!s.inbox.length) return s.inboxSignIn ? blank('Sign in to see your updates', 'They are kept with your account.') : blank('Nothing new', 'News from us will land here.');
  return h(
    'div',
    { class: 'rows' },
    ...s.inbox.map((m) => {
      const image = safeUrl(m.imageUrl);
      return h('button', { class: `card${m.read ? '' : ' unread'}`, onclick: () => open(m) }, image ? h('img', { src: image, alt: '', style: 'width:100%;border-radius:10px' }) : null, h('b', {}, m.title), h('p', {}, m.body), m.createdAt ? h('small', {}, listTime(m.createdAt)) : null);
    }),
  );
};

export const updateDetail = (m: InboxMessage, act: (link: string | null) => void) => {
  const image = safeUrl(m.imageUrl);
  const actions = m.buttons?.length ? m.buttons : m.deepLink ? [{ label: 'Open', link: m.deepLink }] : [];
  return h('div', { class: 'body' }, image ? h('img', { src: image, alt: '' }) : null, h('h3', {}, m.title), h('p', {}, m.body), ...actions.map((a) => h('button', { class: 'primary-btn', onclick: () => act(a.link) }, a.label)));
};

export const articleView = (a: HelpArticle, yes: () => void, chat: (() => void) | null) =>
  h('div', { class: 'body' }, h('h3', {}, a.title), h('p', {}, a.summary), ...(a.body ?? []).map((line) => h('p', {}, line)), h('ol', {}, ...a.steps.map((step) => h('li', {}, step))), h('p', {}, h('b', {}, 'Did this answer it?')), h('button', { class: 'ghost-btn', onclick: yes }, 'Yes'), chat ? h('button', { class: 'primary-btn', onclick: chat }, 'No, chat with us') : null);
