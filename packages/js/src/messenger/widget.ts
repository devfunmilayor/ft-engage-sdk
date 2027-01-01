import { FtEngageChat, type ChatOptions } from '../chat/engine.ts';
import { h } from '../chat_widget/dom.ts';
import { icons } from '../chat_widget/icons.ts';
import { css } from '../chat_widget/styles.ts';
import type { InboxMessage } from '../inbox.ts';
import { browserStorage } from '../storage.ts';
import { MessengerCall, type MakeCall } from './call.ts';
import { callScreen, consent } from './call_view.ts';
import { MessengerData, visibleTabs, type MessengerDataOptions } from './data.ts';
import { articleView, blank, callsView, chatMatches, chatRows, chips, updateDetail, updatesView, type ChatFilter } from './lists.ts';
import { messengerCss } from './styles.ts';
import { ticketBody, ticketsList } from './tickets.ts';
import { threadView } from './thread.ts';
import { tourOverlay, tourSteps, type TourStep } from './tour.ts';
import type { HelpArticle, HelpSource, Tab, TicketItem } from './types.ts';

export interface MessengerOptions extends MessengerDataOptions {
  open?: boolean;
  emojiBaseUrl?: string;
  help?: HelpSource;
  onOpenUpdate?: (message: InboxMessage, link: string | null) => void;
  /** Start with the list and the open chat side by side. A screen under 720 px always shows one at a time. */
  wide?: boolean;
  makeCall?: MakeCall;
}

type Detail = { kind: 'chat'; id?: string } | { kind: 'tickets' } | { kind: 'ticket'; id: string } | { kind: 'update'; id: string } | { kind: 'article'; article: HelpArticle } | { kind: 'topics' } | null;

const TITLES: Record<Tab, string> = { chats: 'Chats', calls: 'Calls', updates: 'Updates', help: 'How can we help?' };

export const mountMessenger = (chat: FtEngageChat, options: MessengerOptions = {}) => {
  const data = new MessengerData(chat, options);
  const host = h('div', { 'data-ft-engage-messenger': '' });
  document.body.append(host);
  const root = host.attachShadow({ mode: 'open' });
  const style = h('style');
  const dot = h('span', { class: 'dot', hidden: true });
  const launcher = h('button', { class: 'launcher', 'aria-label': 'Chat with us', html: icons.chat }, dot);
  const banner = h('div', { class: 'banner', hidden: true }, 'No network. Showing what is saved on this device.');
  const ribbon = h('button', { class: 'ribbon', hidden: true, onclick: () => showCall() }, 'On a call, tap to return');
  const pane = h('div', { class: 'pane' });
  const side = h('div', { class: 'pane side', hidden: true });
  const tabs = h('nav', { class: 'tabs', role: 'tablist' });
  const main = h('div', { class: 'msgr' }, ribbon, banner, side, pane, tabs);
  const panel = h('section', { class: 'panel', hidden: true, role: 'dialog', 'aria-label': 'Support' }, main);
  root.append(style, panel, launcher);

  let open = false;
  let chosen: Tab | null = null;
  let detail: Detail = null;
  let filter: ChatFilter = 'all';
  let query = '';
  let articles: HelpArticle[] | null = null;
  let call: MessengerCall | null = null;
  let screen: ReturnType<typeof callScreen> | null = null;
  let endTour: (() => void) | null = null;
  let offered = false;
  let expanded = !!options.wide;
  let loaded = false;
  let ticket: { id: string; item: TicketItem | null | undefined; seen: number } | null = null;

  const help = () => options.help ?? (data.snapshot.features.help ? data.servedHelp : undefined);
  const tabList = () => visibleTabs(data.snapshot.features, !!help());
  const current = (): Tab => {
    const wanted = chosen ?? data.snapshot.features.tabs.first;
    const list = tabList();
    return wanted && list.includes(wanted) ? wanted : list[0]!;
  };
  const canCall = () => !!data.link && data.snapshot.features.calls && data.snapshot.features.customerCalls && data.snapshot.status === 'ready';

  const load = (tab: Tab) => {
    const f = data.snapshot.features;
    loaded = data.snapshot.status !== 'loading';
    if (tab === 'chats' && f.history) void data.loadHistory();
    if (tab === 'calls' && f.calls && f.history) void data.loadCalls().then(() => data.seeCalls());
    if (tab === 'updates' && f.inbox) void data.loadInbox();
    if (tab === 'help') void searchHelp('');
  };
  const loadTicket = async (id: string) => {
    const seen = data.snapshot.ticketsChanged;
    ticket = { id, item: ticket?.id === id ? ticket.item : undefined, seen };
    const found = await data.ticket(id);
    if (ticket?.id !== id) return;
    ticket = { id, item: found ?? ticket.item ?? null, seen };
    draw();
  };
  const showTickets = () => {
    show({ kind: 'tickets' });
    void data.loadTickets();
  };
  const showTicket = (id: string) => {
    show({ kind: 'ticket', id });
    void loadTicket(id);
  };
  const searchHelp = async (q: string) => {
    articles = (await help()?.search(q).catch(() => [])) ?? [];
    draw();
  };
  const show = (next: Detail) => {
    detail = next;
    if (next?.kind !== 'chat') chat.hide();
    draw();
  };
  const showTab = (tab: Tab) => {
    chosen = tab;
    show(null);
    load(tab);
  };
  const openChat = (id: string) => {
    chosen = 'chats';
    show({ kind: 'chat', id });
    void chat.view(id).then(() => chat.show());
  };
  const newChat = () => {
    const unfinished = data.snapshot.history?.find((c) => c.state !== 'ended' && c.thisDevice !== false);
    if (unfinished) return openChat(unfinished.id);
    const c = chat.snapshot.conversation;
    if ((!c || c.state === 'ended') && data.snapshot.features.topics?.length) return show({ kind: 'topics' });
    startChat();
  };
  const startChat = (topic?: { id: string; title: string }) => {
    const c = chat.snapshot.conversation;
    if (!c || c.state === 'ended') chat.openNewConversation();
    chosen = 'chats';
    show({ kind: 'chat' });
    chat.show();
    if (topic) chat.send(topic.title, { topicId: topic.id });
  };
  const topicList = () =>
    h('div', { class: 'rows' }, ...(data.snapshot.features.topics ?? []).map((t) => h('button', { class: 'item', onclick: () => startChat(t) }, h('span', { class: 'tx' }, h('b', {}, t.title), h('p', {}, t.hint ?? '')))), h('button', { class: 'item', onclick: () => startChat() }, h('span', { class: 'tx' }, h('b', {}, 'Something else'))));
  const openArticle = (entry: HelpArticle) => {
    show({ kind: 'article', article: entry });
    void help()?.article?.(entry.id).then((full) => {
      if (detail?.kind === 'article' && detail.article.id === entry.id) show({ kind: 'article', article: full });
    }).catch(() => undefined);
  };

  const showCall = () => {
    if (!call || !screen) return;
    ribbon.hidden = true;
    main.append(screen.el);
    screen.render();
  };
  const startCall = (next: MessengerCall) => {
    call = next;
    screen = callScreen(
      next,
      () => {
        call = null;
        screen = null;
        ribbon.hidden = true;
      },
      () => {
        screen?.el.remove();
        ribbon.hidden = false;
      },
    );
    showCall();
  };
  const placeCall = async (conversationId: string | null) => {
    if (call || !(await consent(main))) return;
    if (conversationId && chat.snapshot.conversation?.id !== conversationId) await chat.view(conversationId);
    const c = chat.snapshot.conversation;
    if (!c || c.state !== 'agent') {
      if (!c || c.state === 'ended') newChat();
      else openChat(c.id);
      if (!chat.snapshot.conversation) chat.send('Please call me.');
      else await chat.talkToPerson();
      return;
    }
    const next = new MessengerCall(data, c.agentName ?? data.snapshot.theme?.teamName ?? 'Support', null, options.makeCall);
    startCall(next);
    await next.start(c.id);
  };
  const ringing = () => {
    const incoming = data.snapshot.call;
    const rings = incoming?.status === 'ringing' && incoming.startedBy === 'agent';
    if (rings && !call) {
      startCall(new MessengerCall(data, incoming.agentName ?? data.snapshot.theme?.teamName ?? 'Support', incoming.id, options.makeCall));
      if (!open) setOpen(true);
    } else if (!rings && call?.phase === 'ringing') void call.end(true);
  };

  const thread = threadView({ chat, root: main, emojiBaseUrl: options.emojiBaseUrl, back: () => showTab('chats'), call: () => void placeCall(chat.snapshot.conversation?.id ?? null), canCall: () => canCall(), pinned: (id) => data.snapshot.pins.includes(id), togglePin: (id) => void data.togglePin(id), mute: (id, muted) => void data.setMuted(id, muted), email: (id) => data.emailChat(id) });

  const isWide = () => expanded && (globalThis.innerWidth ?? 0) >= 720;
  const grow = () => h('button', { class: 'grow', 'aria-label': expanded ? 'Shrink support' : 'Expand support', 'aria-pressed': String(expanded), onclick: () => {
    expanded = !expanded;
    draw();
  } }, expanded ? '⇥' : '⇤');
  const header = (title: string, ...actions: Array<HTMLElement | null>) => h('div', { class: 'ph' }, h('h2', {}, title), ...actions.slice(0, -1), grow(), ...actions.slice(-1));
  const closeButton = () => h('button', { 'aria-label': 'Close support', class: 'close', html: icons.close, onclick: () => setOpen(false) });

  const chatSearch = h('input', { class: 'search', type: 'search', 'data-tour': 'history', placeholder: 'Search messages and people' }) as HTMLInputElement;
  chatSearch.addEventListener('change', () => {
    query = chatSearch.value.trim();
    void data.loadHistory(query);
  });
  const helpSearch = h('input', { class: 'search', type: 'search', placeholder: 'Search help articles' }) as HTMLInputElement;
  helpSearch.addEventListener('change', () => void searchHelp(helpSearch.value.trim()));

  const chatsPane = () => {
    const s = data.snapshot;
    const c = chat.snapshot.conversation;
    const rows = s.features.history ? (s.history ?? []) : [c, ...chat.snapshot.earlier].flatMap((x) => (x ? [{ id: x.id, title: null, state: x.state, agentName: x.agentName, agentAvatarUrl: null, agentOnline: null, lastMessage: null, unread: 0, lastMessageAt: x.createdAt }] : []));
    const shown = rows.filter((r) => chatMatches(r, filter));
    return [
      header('Chats', h('button', { 'aria-label': 'Replay the tour', class: 'replay', onclick: replay }, '?'), h('button', { class: 'new', 'aria-label': 'New chat', 'data-tour': 'newChat', onclick: newChat }, '+'), closeButton()),
      s.features.history ? chatSearch : null,
      s.features.tickets ? h('button', { class: 'tentry', onclick: showTickets }, 'Your tickets', h('span', { 'aria-hidden': 'true' }, '›')) : null,
      chips<ChatFilter>([['all', 'All'], ['unread', 'Unread'], ['open', 'Open'], ['resolved', 'Resolved']], filter, (f) => {
        filter = f;
        draw();
      }),
      !rows.length && s.features.history && s.history === null
        ? s.status === 'offline' ? blank('Chats could not be loaded', 'Check your connection and try again.', 'Try again', () => void data.reload()) : blank('Loading', 'One moment.')
        : shown.length ? chatRows(shown, detail?.kind === 'chat' ? (detail.id ?? c?.id ?? null) : null, openChat, s.pins) : rows.length || query ? blank('Nothing found', 'Try another word or filter.') : blank('No chats yet', 'Ask us anything. Your messages stay here.', 'Start a chat', newChat),
    ];
  };

  const listPane = (tab: Tab): Array<HTMLElement | null> => {
    const s = data.snapshot;
    const stopped = s.status === 'paused' || s.status === 'signin';
    if ((tab === 'chats' && !s.features.chats) || (stopped && (tab === 'chats' || tab === 'calls'))) {
      const team = s.theme?.teamName ?? 'Support';
      return [header(TITLES[tab], closeButton()), s.status === 'signin' ? blank('Chats could not be opened', `We could not confirm your account with ${team}. Your history is safe.`, 'Try again', () => void data.reload()) : blank(stopped ? `${team} chat is paused` : 'Chat is not available', 'Your history is safe. Help articles and updates still work.')];
    }
    if (tab === 'chats') return chatsPane();
    if (tab === 'calls') return [header('Calls', closeButton()), ...callsView(s, (f) => void data.loadCalls(f), canCall() ? (id) => void placeCall(id) : null, openChat)];
    if (tab === 'updates') {
      const unread = (s.inbox ?? []).filter((m) => !m.read).map((m) => m.id);
      return [
        header('Updates', unread.length ? h('button', { class: 'read-all', onclick: () => void data.readInbox(unread) }, 'Mark all read') : null, closeButton()),
        updatesView(s, (m) => {
          if (!m.read) void data.readInbox([m.id]);
          show({ kind: 'update', id: m.id });
        }),
      ];
    }
    return [
      header(TITLES.help, closeButton()),
      helpSearch,
      h('div', { class: 'rows' }, ...(articles ?? []).map((a) => h('button', { class: 'item', onclick: () => openArticle(a) }, h('span', { class: 'tx' }, h('b', {}, a.title), h('p', {}, a.topic))))),
      s.features.chats ? h('button', { class: 'ghost-btn', style: 'margin:0 14px 12px', onclick: newChat }, 'Chat with us') : null,
    ];
  };

  const backHeader = (title: string, back = () => show(null)) => h('div', { class: 'dh' }, h('button', { class: 'back', 'aria-label': 'Back', onclick: back }, '‹'), h('div', { class: 'who' }, h('b', {}, title)));

  const draw = () => {
    const s = data.snapshot;
    style.textContent = css(s.theme ?? chat.snapshot.theme) + messengerCss;
    banner.hidden = s.status !== 'offline';
    const tab = current();
    const wide = isWide();
    panel.classList.toggle('wide', wide);
    side.hidden = !wide;
    if (wide) {
      const typing = root.activeElement;
      side.replaceChildren(...listPane(tab).filter((x): x is HTMLElement => !!x));
      if (typing === chatSearch || typing === helpSearch) (typing as HTMLInputElement).focus();
    }
    const update = detail?.kind === 'update' ? s.inbox?.find((m) => m.id === (detail as { id: string }).id) : undefined;
    if (detail?.kind === 'chat') {
      if (pane.firstElementChild !== thread.el) pane.replaceChildren(thread.el);
      thread.render(chat.snapshot, s);
    } else if (detail?.kind === 'tickets') {
      pane.replaceChildren(backHeader('Your tickets'), ticketsList(s, showTicket, () => void data.loadTickets(), () => void data.loadTickets(true)));
    } else if (detail?.kind === 'ticket') {
      const id = detail.id;
      if (ticket && ticket.seen !== s.ticketsChanged) void loadTicket(id);
      const item = ticket?.id === id ? ticket.item : undefined;
      const title = item ? `Ticket #${item.number}` : 'Ticket';
      const back = () => showTickets();
      const head = backHeader(title, back);
      head.classList.add('always');
      pane.replaceChildren(head, ticketBody(item, () => void loadTicket(id), openChat));
    } else if (detail?.kind === 'topics') {
      const head = backHeader('What is it about?');
      head.classList.add('always');
      pane.replaceChildren(head, topicList());
    } else if (update) {
      pane.replaceChildren(backHeader('Updates'), updateDetail(update, (link) => {
        if (options.onOpenUpdate) options.onOpenUpdate(update, link);
        else if (link && /^https?:\/\//.test(link)) globalThis.open?.(link, '_blank', 'noopener');
      }));
    } else if (detail?.kind === 'article') {
      const article = detail.article;
      pane.replaceChildren(backHeader(article.topic || 'Help'), articleView(article, () => help()?.helpful?.(article.id, true), s.features.chats ? () => {
        help()?.helpful?.(article.id, false);
        newChat();
      } : null));
    } else if (wide) {
      pane.replaceChildren(blank('Nothing selected', 'Pick something from the list.'));
    } else {
      const typing = root.activeElement;
      pane.replaceChildren(...listPane(tab).filter((x): x is HTMLElement => !!x));
      if (typing === chatSearch || typing === helpSearch) (typing as HTMLInputElement).focus();
    }
    const counts: Record<Tab, number | null> = { chats: s.badges.chats, calls: s.badges.missedCalls, updates: s.badges.inbox, help: null };
    const list = tabList();
    tabs.hidden = (!!detail && !wide) || list.length < 2;
    tabs.replaceChildren(...list.map((t) => h('button', { role: 'tab', 'aria-selected': String(t === tab), 'data-tour': `tab-${t}`, onclick: () => showTab(t) }, t === 'help' ? 'Help' : TITLES[t], counts[t] ? h('span', { class: 'badge' }, String(counts[t])) : null)));
    const total = (s.badges.chats ?? 0) + (s.badges.missedCalls ?? 0) + (s.badges.inbox ?? 0);
    dot.hidden = open || total === 0;
    dot.textContent = String(total);
  };

  const tourShow = (step: TourStep) => {
    if (step.tab) chosen = step.tab;
    detail = step.inChat ? { kind: 'chat' } : null;
    draw();
  };
  const replay = () => {
    endTour?.();
    endTour = tourOverlay(main, tourSteps(data.snapshot, !!help(), canCall()), tourShow, (status, step) => {
      endTour = null;
      show(null);
      void data.saveTour(status, step);
    });
  };
  const offerTour = async () => {
    if (!open || offered || data.snapshot.status !== 'ready') return;
    offered = true;
    if (await data.tourDue()) replay();
  };

  const setOpen = (v: boolean) => {
    open = v;
    panel.hidden = !v;
    launcher.innerHTML = v ? icons.down : icons.chat;
    launcher.append(dot);
    if (v) {
      load(current());
      if (detail?.kind === 'chat') chat.show();
      if (detail?.kind === 'tickets') void data.loadTickets();
      void offerTour();
    } else chat.hide();
    draw();
  };

  const stopData = data.subscribe((s) => {
    if (open && !loaded && s.status !== 'loading') load(current());
    draw();
    ringing();
    void offerTour();
  });
  const stopChat = chat.subscribe((s) => {
    if (detail?.kind === 'chat') thread.render(s, data.snapshot);
  });
  const onVisibility = () => {
    if (!open) return;
    if (globalThis.document?.visibilityState === 'hidden') chat.hide();
    else {
      if (detail?.kind === 'chat') chat.show();
      data.overview(['chats', 'calls', 'inbox', 'settings', 'presence']);
    }
  };
  globalThis.document?.addEventListener?.('visibilitychange', onVisibility);
  let narrow = !isWide();
  const onResize = () => {
    if (narrow === !isWide()) return;
    narrow = !isWide();
    draw();
  };
  globalThis.addEventListener?.('resize', onResize);
  launcher.addEventListener('click', () => setOpen(!open));
  const ready = data.start();
  if (options.open) setOpen(true);
  return {
    data,
    ready,
    root,
    open: () => setOpen(true),
    close: () => setOpen(false),
    destroy: () => {
      stopData();
      stopChat();
      endTour?.();
      void call?.end();
      data.dispose();
      chat.leaveView();
      chat.hide();
      globalThis.document?.removeEventListener?.('visibilitychange', onVisibility);
      globalThis.removeEventListener?.('resize', onResize);
      host.remove();
    },
  };
};

export const startMessenger = async (options: ChatOptions & MessengerOptions) => mountMessenger(await FtEngageChat.start({ storage: browserStorage('ft_engage_chat.'), ...options }), options);
