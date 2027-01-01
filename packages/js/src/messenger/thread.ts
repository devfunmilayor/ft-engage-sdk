import type { FtEngageChat } from '../chat/engine.ts';
import type { ChatMessage, ChatSnapshot } from '../chat/types.ts';
import { composer } from '../chat_widget/composer.ts';
import { h } from '../chat_widget/dom.ts';
import { icons } from '../chat_widget/icons.ts';
import { DEFAULT_EMOJI_BASE, ratingSheet } from '../chat_widget/rating.ts';
import { renderMessage } from '../chat_widget/render.ts';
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
}

export const threadView = (host: ThreadHost) => {
  const { chat } = host;
  const title = h('b');
  const sub = h('small');
  const callButton = h('button', { 'aria-label': 'Call', 'data-tour': 'callButton', hidden: true, onclick: () => host.call() }, 'Call');
  const person = h('button', { 'aria-label': 'Talk to a person', hidden: true, onclick: () => void chat.talkToPerson() }, 'Person');
  const end = h('button', { 'aria-label': 'End chat', hidden: true, onclick: () => void chat.end() }, 'End');
  const pin = h('button', { 'aria-label': 'Pin chat', hidden: true, onclick: () => snap.conversation && host.togglePin(snap.conversation.id) }, 'Pin');
  const header = h('div', { class: 'dh' }, h('button', { class: 'back', 'aria-label': 'Back', onclick: () => host.back() }, '‹'), h('div', { class: 'who' }, title, sub), pin, person, callButton, end);
  const list = h('div', { class: 'list', role: 'log', 'aria-live': 'polite' });
  const notice = h('div', { class: 'banner', hidden: true });
  const write = composer(chat, (text) => {
    notice.hidden = false;
    notice.textContent = text;
  });
  const writer = h('div', { 'data-tour': 'composer' }, write.el);
  const footer = h('div');
  const el = h('div', { class: 'pane thread' }, header, notice, list, footer);
  const rated = new Set<string>();
  const urls = new Map<string, HTMLElement>();
  let snap: ChatSnapshot = chat.snapshot;
  let asked = false;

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

  const messages = () => {
    const rows = snap.messages.map((m, i) => {
      const prev = snap.messages[i - 1];
      const first = !prev || prev.author !== m.author || prev.kind === 'system';
      const key = `${m.id}|${m.pending}|${m.failed}|${m.deleted}|${m.seq <= (snap.conversation?.agentReadSeq ?? 0)}|${first}|${host.canCall()}|${snap.conversation?.state}`;
      const old = urls.get(m.id);
      if (old?.getAttribute('data-key') === key) return old;
      const row = m.meta?.event === 'call' ? callCard(m) : renderMessage(m, first, { ...ctx, conversation: snap.conversation, dataSaver: snap.options.dataSaver });
      row.setAttribute('data-key', key);
      urls.set(m.id, row);
      return row;
    });
    if (snap.agentTyping) rows.push(h('div', { class: 'typing', 'aria-label': `${snap.agentTyping} is typing` }, h('i'), h('i'), h('i')));
    if (!snap.messages.length) rows.push(h('div', { class: 'empty' }, h('b', {}, snap.theme.greeting), 'Ask anything.'));
    list.replaceChildren(...rows);
    list.scrollTop = list.scrollHeight;
  };

  const render = (s: ChatSnapshot, m: MessengerSnapshot) => {
    snap = s;
    const c = s.conversation;
    const here = m.history?.find((x) => x.id === c?.id);
    const team = s.theme.teamName ?? 'Support';
    title.textContent = c?.state === 'agent' ? (c.agentName ?? team) : team;
    sub.textContent = s.agentTyping ? `${s.agentTyping} is typing…` : c?.state === 'agent' && here?.agentOnline ? 'Online' : c?.state === 'queued' ? 'Connecting you to a person' : c?.state === 'bot' ? 'AI assistant' : (m.features.replyTime ?? 'Send us a message');
    const open = !!c && c.state !== 'ended';
    end.hidden = !open;
    pin.hidden = !c;
    const kept = !!c && host.pinned(c.id);
    pin.textContent = kept ? 'Unpin' : 'Pin';
    pin.setAttribute('aria-label', kept ? 'Unpin chat' : 'Pin chat');
    person.hidden = !(open && c.state === 'bot');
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
        ? locked('Chat is paused. Your history is safe.')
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
