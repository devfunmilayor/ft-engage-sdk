import type { FtEngageChat } from '../chat/engine.ts';
import type { ChatMessage, ChatSnapshot } from '../chat/types.ts';
import { composer } from '../chat_widget/composer.ts';
import { h } from '../chat_widget/dom.ts';
import { icons } from '../chat_widget/icons.ts';
import { DEFAULT_EMOJI_BASE, ratingSheet } from '../chat_widget/rating.ts';
import { renderMessage } from '../chat_widget/render.ts';
import { searchMessages } from '../chat/search.ts';
import { callCardAlert, callCardTitle, spoken } from './format.ts';
import type { MessengerSnapshot } from './data.ts';

export interface ThreadHost {
  chat: FtEngageChat;
  root: HTMLElement;
  emojiBaseUrl?: string;
  back: () => void;
  call: () => void;
  canCall: () => boolean;
  pinned: (conversationId: string) => boolean;
  togglePin: (conversationId: string) => void;
  mute: (conversationId: string, muted: boolean) => void;
  email: (conversationId: string) => Promise<string>;
}

export const threadView = (host: ThreadHost) => {
  const { chat } = host;
  const title = h('b');
  const sub = h('small');
  const callButton = h('button', { 'aria-label': 'Call', 'data-tour': 'callButton', hidden: true, html: icons.phone, onclick: () => host.call() });
  const menu = h('div', { class: 'menu', role: 'menu', hidden: true });
  const more = h('button', { 'aria-label': 'More', 'aria-haspopup': 'menu', 'aria-expanded': 'false', html: icons.more, onclick: () => showMenu(menu.hidden) });
  const showMenu = (yes: boolean) => {
    menu.hidden = !yes;
    more.setAttribute('aria-expanded', String(yes));
  };
  const item = (label: string, run: () => void) => h('button', { role: 'menuitem', onclick: () => {
    showMenu(false);
    run();
  } }, label);
  const header = h('div', { class: 'dh' }, h('button', { class: 'back', 'aria-label': 'Back', onclick: () => host.back() }, '‹'), h('div', { class: 'who' }, title, sub), callButton, more);
  const find = h('input', { class: 'find', type: 'search', 'aria-label': 'Search in this chat', placeholder: 'Search in this chat' }) as HTMLInputElement;
  const found = h('small', { role: 'status' });
  const finder = h('div', { class: 'finder', hidden: true }, find, found, h('button', { 'aria-label': 'Close search', html: icons.close, onclick: () => search(null) }));
  let query = '';
  const search = (next: string | null) => {
    finder.hidden = next === null;
    query = next ?? '';
    find.value = query;
    if (next !== null) find.focus?.();
    messages();
  };
  find.addEventListener('input', () => {
    query = find.value;
    messages();
  });
  finder.addEventListener('keydown', (e) => {
    if ((e as KeyboardEvent).key === 'Escape') search(null);
  });
  const list = h('div', { class: 'list', role: 'log', 'aria-live': 'polite' });
  const notice = h('div', { class: 'banner', hidden: true });
  const write = composer(chat, (text) => {
    notice.hidden = false;
    notice.textContent = text;
  });
  const writer = h('div', { 'data-tour': 'composer' }, write.el);
  const footer = h('div');
  const el = h('div', { class: 'pane thread' }, header, menu, finder, notice, list, footer);
  const rated = new Set<string>();
  const urls = new Map<string, HTMLElement>();
  let snap: ChatSnapshot = chat.snapshot;
  let asked = false;
  let menuFor: string | undefined;

  const ctx = {
    byId: (id: string | null) => (id ? snap.messages.find((m) => m.id === id) : undefined),
    mediaUrl: (k: string) => chat.mediaUrl(k),
    onReply: (m: ChatMessage) => {
      write.replyTo(m);
      write.focus();
    },
    onJump: (id: string) => urls.get(id)?.scrollIntoView?.({ behavior: 'smooth', block: 'center' }),
    onView: (url: string) => host.root.append(h('div', { class: 'viewer', onclick: (e: Event) => (e.currentTarget as HTMLElement).remove() }, h('img', { src: url, alt: '' }))),
  };

  const callCard = (m: ChatMessage) => {
    const alert = callCardAlert(m.meta);
    const missed = m.meta?.callStatus === 'missed';
    const detail = !missed && typeof m.meta?.seconds === 'number' ? `${spoken(m.meta.seconds)}, recorded` : new Date(m.at).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
    return h(
      'div',
      { class: `callcard${alert ? ' alert' : ''}`, 'data-id': m.id },
      h('span', { class: 'k', 'aria-hidden': 'true', html: icons.phone }),
      h('span', { class: 'tx' }, h('b', {}, callCardTitle(m.meta)), h('small', {}, detail)),
      host.canCall() ? h('button', { class: 'call-back', onclick: () => host.call() }, snap.conversation?.state === 'ended' ? 'Request a call back' : 'Call back') : null,
    );
  };

  let reacting = false;
  const messages = () => {
    const searching = !!query.trim();
    const shown = searchMessages(snap.messages, query);
    const rows = shown.map((m, i) => {
      const prev = shown[i - 1];
      const first = !prev || prev.author !== m.author || prev.kind === 'system';
      const key = `${reacting}|${(m.reactions ?? []).map((r) => r.by + r.emoji).join('')}|${m.id}|${m.pending}|${m.failed}|${m.deleted}|${m.seq <= (snap.conversation?.agentReadSeq ?? 0)}|${first}|${host.canCall()}|${snap.conversation?.state}|${query}|${snap.upload?.clientId === m.clientId ? snap.upload?.percent : ''}`;
      const old = urls.get(m.id);
      if (old?.getAttribute('data-key') === key) return old;
      const row = m.meta?.event === 'call' ? callCard(m) : renderMessage(m, first, { ...ctx, conversation: snap.conversation, dataSaver: snap.options.dataSaver, query, upload: snap.upload, react: reacting && snap.conversation?.state !== 'ended' ? (id, emoji) => void chat.react(id, emoji) : undefined });
      row.setAttribute('data-key', key);
      urls.set(m.id, row);
      return row;
    });
    const n = shown.length;
    found.textContent = searching ? `${n} ${n === 1 ? 'match' : 'matches'}` : '';
    if (searching && snap.hasOlder) rows.unshift(h('button', { class: 'earlier', onclick: () => void chat.loadOlder() }, 'Search earlier messages'));
    if (searching && !n) rows.push(h('div', { class: 'empty' }, 'No message has that word.'));
    if (!searching && snap.conversation?.state === 'bot') rows.push(h('button', { class: 'person', onclick: () => void chat.talkToPerson() }, 'Talk to a person'));
    if (!searching && snap.agentTyping) rows.push(h('div', { class: 'typing', 'aria-label': `${snap.agentTyping} is typing` }, h('i'), h('i'), h('i')));
    if (!searching && !snap.messages.length) rows.push(h('div', { class: 'empty' }, h('b', {}, snap.theme.greeting), 'Ask anything.'));
    list.replaceChildren(...rows);
    if (!searching) list.scrollTop = list.scrollHeight;
  };

  const render = (s: ChatSnapshot, m: MessengerSnapshot) => {
    snap = s;
    reacting = !!m.features.reactions;
    const c = s.conversation;
    const here = m.history?.find((x) => x.id === c?.id);
    const team = s.theme.teamName ?? 'Support';
    title.textContent = c?.state === 'agent' ? (c.agentName ?? team) : team;
    sub.textContent = s.agentTyping ? `${s.agentTyping} is typing…` : c?.state === 'agent' && here?.agentOnline ? 'Online' : c?.state === 'queued' ? 'Connecting you to a person' : c?.state === 'bot' ? 'AI assistant' : (m.features.replyTime ?? 'Send us a message');
    const open = !!c && c.state !== 'ended';
    if (c?.id !== menuFor) {
      menuFor = c?.id;
      showMenu(false);
      finder.hidden = true;
      query = '';
      find.value = '';
    }
    const kept = !!c && host.pinned(c.id);
    menu.replaceChildren(
      item('Search in this chat', () => search('')),
      ...(c ? [item(kept ? 'Unpin chat' : 'Pin chat', () => host.togglePin(c.id))] : []),
      ...(c && m.features.mute ? [item(m.features.mutedChats?.includes(c.id) ? 'Unmute this chat' : 'Mute this chat', () => host.mute(c.id, !m.features.mutedChats?.includes(c.id)))] : []),
      ...(c && m.features.emailCopy ? [item('Email me a copy', () => void host.email(c.id).then((line) => {
        notice.hidden = false;
        notice.textContent = line;
      }))] : []),
      ...(open ? [item('End chat', () => void chat.end())] : []),
    );
    callButton.hidden = !host.canCall() || c?.state === 'ended';
    write.allow(m.features);
    if (s.screen === 'asked' && !asked) {
      asked = true;
      void chat.answerScreenShare(false);
      notice.hidden = false;
      notice.textContent = `${s.screenAskedBy ?? 'The team'} asked to see your screen. Screen sharing works in our mobile app.`;
    }
    if (s.conduct) {
      notice.hidden = false;
      notice.textContent = s.conduct.text;
    }
    messages();
    const locked = (text: string, action?: HTMLElement) => h('div', { class: 'locked' }, h('span', { html: icons.lock }), text, action);
    const next = !m.features.chats
      ? locked('New messages are switched off.')
      : s.status === 'paused' || s.status === 'off'
        ? locked(s.error === 'identity_required' || s.error === 'device_proof_required' ? 'We could not confirm your account, so this message cannot be sent.' : 'Chat is paused. Your history is safe.')
        : c?.state === 'ended'
          ? locked('This chat has ended.', h('button', { class: 'cta', onclick: () => chat.startNewChat() }, 'Start a new chat'))
          : open && here?.canReply === false
            ? locked('You can read this chat here, but not reply.')
            : writer;
    if (footer.firstElementChild !== next) footer.replaceChildren(next);
    if (c?.state === 'ended' && c.rating === null && !rated.has(c.id)) {
      rated.add(c.id);
      el.append(ratingSheet((r, comment) => void chat.rate(r, comment), host.emojiBaseUrl ?? DEFAULT_EMOJI_BASE));
    }
    if (s.messages.some((x) => x.author !== 'customer' && x.seq > (c?.customerReadSeq ?? 0))) chat.seen();
  };

  return { el, render };
};
