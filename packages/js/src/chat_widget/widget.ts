import { browserStorage } from '../storage.ts';
import { FtEngageChat, type ChatOptions } from '../chat/engine.ts';
import type { ChatMessage, ChatSnapshot } from '../chat/types.ts';
import { composer } from './composer.ts';
import { h } from './dom.ts';
import { icons } from './icons.ts';
import { DEFAULT_EMOJI_BASE, ratingSheet } from './rating.ts';
import { renderMessage } from './render.ts';
import { css } from './styles.ts';

export interface WidgetOptions {
  /** Open the panel straight away. */
  open?: boolean;
  /** Where the animated rating emoji come from; your own copy of Noto Animated Emoji, for example. */
  emojiBaseUrl?: string;
}

const day = (iso: string) => new Date(iso).toDateString();
const sig = (m: ChatMessage, read: number) => `${m.seq}|${m.pending ? 'p' : ''}${m.failed ? 'f' : ''}|${m.deleted ? 'd' : ''}|${m.body.length}|${m.attachment?.key ?? ''}|${m.author === 'customer' && m.seq <= read ? 'r' : ''}`;

/**
 * Mounts the chat on any web page: a launcher bubble and a panel, inside a shadow root so the page's styles can't
 * reach it. Returns controls to open, close and remove it.
 */
export const mountChatWidget = (chat: FtEngageChat, options: WidgetOptions = {}) => {
  const host = h('div', { 'data-ft-engage-chat': '' });
  document.body.append(host);
  const root = host.attachShadow({ mode: 'open' });
  const style = h('style');
  const dot = h('span', { class: 'dot', hidden: true });
  const launcher = h('button', { class: 'launcher', 'aria-label': 'Chat with us', html: icons.chat }, dot);
  const name = h('div', { class: 'name' });
  const sub = h('div', { class: 'sub' });
  const avatar = h('div', { class: 'avatar' });
  const banner = h('div', { class: 'banner', hidden: true });
  const list = h('div', { class: 'list', role: 'log', 'aria-live': 'polite' });
  const write = composer(chat, (text) => {
    banner.hidden = false;
    banner.className = 'banner';
    banner.textContent = text;
    noticeUntil = Date.now() + 6000;
    setTimeout(() => Date.now() >= noticeUntil && (banner.hidden = true), 6000);
  });
  const footer = h('div');
  const notifyBox = h('input', { type: 'checkbox', onchange: (e: Event) => void chat.setNotifications((e.target as HTMLInputElement).checked) }) as HTMLInputElement;
  const menu = h('div', { class: 'menu', hidden: true, role: 'menu' }, h('label', { role: 'menuitemcheckbox' }, notifyBox, 'Chat notifications'));
  const endItem = h('button', { role: 'menuitem', onclick: () => ((menu.hidden = true), void chat.end()) }, 'End chat');
  menu.append(endItem);
  const more = h('button', { 'aria-label': 'More', 'aria-haspopup': 'menu', html: icons.more, onclick: () => (menu.hidden = !menu.hidden) });
  const panel = h(
    'section',
    { class: 'panel', hidden: true, role: 'dialog', 'aria-label': 'Chat' },
    h('header', {}, avatar, h('div', { class: 'who' }, name, sub), more, h('button', { 'aria-label': 'Close chat', html: icons.close, onclick: () => setOpen(false) })),
    menu,
    banner,
    list,
    footer,
  );
  root.append(style, panel, launcher);
  let open = false;
  let seenSeq = 0;
  let rated = new Set<string>();
  let snap: ChatSnapshot = chat.snapshot;
  const nodes = new Map<string, { el: HTMLElement; sig: string }>();

  const atBottom = () => list.scrollHeight - list.scrollTop - list.clientHeight < 60;
  const ctx = {
    byId: (id: string | null) => (id ? snap.messages.find((m) => m.id === id) : undefined),
    mediaUrl: (k: string) => chat.mediaUrl(k),
    onReply: (m: ChatMessage) => {
      write.replyTo(m);
      write.focus();
    },
    onJump: (id: string) => {
      const el = nodes.get(id)?.el;
      el?.scrollIntoView({ behavior: 'smooth', block: 'center' });
      const b = el?.querySelector('.bubble');
      b?.classList.remove('flash');
      void (b as HTMLElement | null)?.offsetWidth;
      b?.classList.add('flash');
    },
    onView: (url: string) => root.append(h('div', { class: 'viewer', onclick: (e: Event) => (e.currentTarget as HTMLElement).remove() }, h('img', { src: url, alt: '' }))),
    conversation: snap.conversation,
    dataSaver: snap.options.dataSaver,
  };

  const reconcile = () => {
    const stick = atBottom();
    const want: HTMLElement[] = [];
    let lastDay = '';
    snap.messages.forEach((m, i) => {
      const d = day(m.at);
      if (d !== lastDay) {
        lastDay = d;
        const key = `d:${d}`;
        if (!nodes.has(key)) nodes.set(key, { el: h('div', { class: 'chip' }, new Date(m.at).toLocaleDateString([], { day: 'numeric', month: 'short', year: 'numeric' })), sig: '' });
        want.push(nodes.get(key)!.el);
      }
      const prev = snap.messages[i - 1];
      const first = !prev || prev.author !== m.author || prev.kind === 'system' || Date.parse(m.at) - Date.parse(prev.at) > 180_000;
      const key = m.pending ? `c:${m.clientId}` : m.id;
      const s = sig(m, snap.conversation?.agentReadSeq ?? 0) + (m.reactions ?? []).map((r) => r.by + r.emoji).join('') + (first ? '1' : '0') + (snap.upload?.clientId === m.clientId ? `|${snap.upload?.percent}` : '');
      let entry = nodes.get(key) ?? (m.clientId ? nodes.get(`c:${m.clientId}`) : undefined);
      if (!entry || entry.sig !== s) {
        const el = renderMessage(m, first, { ...ctx, conversation: snap.conversation, dataSaver: snap.options.dataSaver, upload: snap.upload });
        if (entry) el.querySelector('.bubble')?.setAttribute('style', 'animation:none');
        entry = { el, sig: s };
      }
      nodes.set(key, entry);
      want.push(entry.el);
    });
    if (snap.agentTyping) want.push(h('div', { class: 'typing', 'aria-label': `${snap.agentTyping} is typing` }, h('i'), h('i'), h('i')));
    if (!snap.messages.length) want.push(h('div', { class: 'empty' }, h('b', {}, snap.theme.greeting), 'Ask anything. You can send photos and voice notes too.'));
    want.forEach((el, i) => {
      if (list.children[i] !== el) list.insertBefore(el, list.children[i] ?? null);
    });
    while (list.children.length > want.length) list.lastElementChild!.remove();
    if (stick) list.scrollTop = list.scrollHeight;
  };

  let noticeUntil = 0;
  let conductTimer: ReturnType<typeof setTimeout> | undefined;
  const render = (s: ChatSnapshot) => {
    const before = snap;
    snap = s;
    style.textContent = css(s.theme);
    const c = s.conversation;
    const withRep = c?.state === 'agent';
    const team = s.theme.teamName ?? 'Support';
    const title = withRep ? (c?.agentName ?? team) : team;
    const photo = withRep && c?.agentAvatarUrl ? c.agentAvatarUrl : s.theme.avatarUrl;
    name.textContent = title;
    avatar.replaceChildren(photo && /^https:\/\//.test(photo) ? h('img', { alt: '', src: photo }) : title[0]!.toUpperCase());
    if (withRep) avatar.append(h('span', { class: 'online' }));
    const ai = c?.state === 'bot' && !s.agentTyping;
    sub.replaceChildren(
      ...(ai ? [h('span', { class: 'ai', html: icons.sparkle, 'aria-hidden': 'true' })] : []),
      s.agentTyping
        ? `${s.agentTyping} is typing…`
        : withRep
          ? 'Online'
          : c?.state === 'queued'
            ? 'Connecting you to a person'
            : c?.state === 'ended'
              ? 'Chat ended'
              : c?.state === 'bot'
                ? 'AI assistant'
                : 'We usually reply in a few minutes',
    );
    notifyBox.checked = s.notify !== false;
    endItem.hidden = !c || c.state === 'ended';
    banner.onclick = s.conduct ? () => chat.dismissConduct() : null;
    if (s.conduct) {
      banner.hidden = false;
      banner.className = `banner${s.conduct.level === 'strict' ? ' bad' : ''}`;
      banner.textContent = s.conduct.text;
      if (s.conduct.level !== 'strict' && !conductTimer) {
        conductTimer = setTimeout(() => {
          conductTimer = undefined;
          chat.dismissConduct();
        }, 9000);
      }
    } else if (s.screen === 'asked') {
      void chat.answerScreenShare(false);
      noticeUntil = Date.now() + 6000;
      banner.hidden = false;
      banner.className = 'banner';
      banner.textContent = `${s.screenAskedBy ?? 'The team'} asked to see your screen. Screen sharing works in our mobile app.`;
      setTimeout(() => Date.now() >= noticeUntil && (banner.hidden = true), 6000);
    } else if (Date.now() >= noticeUntil) {
      banner.hidden = !(s.status === 'offline' || (before.status === 'offline' && s.status === 'ready'));
      banner.className = `banner${s.status === 'ready' ? ' ok' : ''}`;
      banner.textContent = s.status === 'offline' ? "You're offline. Messages will send when you're back." : 'Back online';
      if (s.status === 'ready' && before.status === 'offline') setTimeout(() => (banner.hidden = true), 2000);
    }
    reconcile();
    footer.replaceChildren(
      s.status === 'paused' || s.status === 'off'
        ? h('div', { class: 'locked' }, 'Chat is unavailable right now. Please try again later.')
        : c?.state === 'ended'
          ? h('div', { class: 'locked' }, h('span', { html: icons.lock }), 'This chat has ended.', h('button', { class: 'cta', onclick: () => chat.startNewChat() }, 'Start a new chat'))
          : write.el,
    );
    if (c?.state === 'ended' && c.rating === null && !rated.has(c.id) && open) {
      rated.add(c.id);
      panel.append(ratingSheet((r, comment) => void chat.rate(r, comment), options.emojiBaseUrl ?? DEFAULT_EMOJI_BASE));
    }
    const fresh = s.messages.filter((m) => m.author !== 'customer' && !m.pending && m.seq > seenSeq).length;
    dot.hidden = open || fresh === 0;
    dot.textContent = String(fresh);
    if (open && atBottom()) {
      seenSeq = Math.max(seenSeq, ...s.messages.map((m) => m.seq));
      chat.seen();
    }
  };

  const setOpen = (v: boolean) => {
    open = v;
    panel.hidden = !v;
    launcher.innerHTML = v ? icons.down : icons.chat;
    launcher.append(dot);
    if (v) {
      chat.show();
      setTimeout(() => {
        list.scrollTop = list.scrollHeight;
        write.focus();
      }, 50);
    } else chat.hide();
    render(snap);
  };

  /** A hidden tab is not reading: replies must push instead. */
  const onVisibility = () => {
    if (!open) return;
    if (globalThis.document?.visibilityState === 'hidden') chat.hide();
    else chat.show();
  };
  globalThis.document?.addEventListener?.('visibilitychange', onVisibility);
  launcher.addEventListener('click', () => setOpen(!open));
  list.addEventListener('scroll', () => {
    if (list.scrollTop < 80) void chat.loadOlder();
    if (atBottom()) render(snap);
  });
  const stop = chat.subscribe(render);
  if (options.open) setOpen(true);
  return {
    open: () => setOpen(true),
    close: () => setOpen(false),
    destroy: () => {
      stop();
      globalThis.document?.removeEventListener?.('visibilitychange', onVisibility);
      chat.hide();
      host.remove();
      rated = new Set();
    },
  };
};

/** One line on a website: starts the chat with your chat key and shows the launcher. */
/** Starts chat and mounts the widget. History and unsent messages are kept in localStorage unless you pass `storage`. */
export const startChatWidget = async (options: ChatOptions & WidgetOptions) => mountChatWidget(await FtEngageChat.start({ storage: browserStorage('ft_engage_chat.'), ...options }), options);
