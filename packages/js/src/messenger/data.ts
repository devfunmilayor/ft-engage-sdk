import { ChatPaused, ChatProblem } from '../chat/api.ts';
import type { FtEngageChat } from '../chat/engine.ts';
import { ChatLink } from '../chat/link.ts';
import type { ChatTheme } from '../chat/types.ts';
import { parseInbox, type InboxMessage } from '../inbox.ts';
import { NO_FEATURES, type ActiveCall, type Badges, type CallFilter, type CallItem, type Features, type HistoryItem, type Tab, type HelpArticle, type HelpSource, type TicketItem } from './types.ts';

export interface MessengerSnapshot {
  status: 'loading' | 'ready' | 'offline' | 'paused' | 'signin';
  theme: ChatTheme | null;
  features: Features;
  badges: Badges;
  teamOnline: boolean | null;
  call: ActiveCall | null;
  history: HistoryItem[] | null;
  historyCursor: string | null;
  query: string;
  calls: CallItem[] | null;
  callsCursor: string | null;
  filter: CallFilter;
  inbox: InboxMessage[] | null;
  inboxSignIn: boolean;
  /** Chats pinned on this device. */
  pins: string[];
  /** Null until asked for: not known is not the same as none. */
  tickets: TicketItem[] | null;
  ticketsCursor: string | null;
  ticketsFailed: boolean;
  /** Goes up each time the server says tickets changed, so an open ticket is read again. */
  ticketsChanged: number;
}

export interface MessengerDataOptions {
  jitter?: () => number;
  presenceMs?: number;
}

const empty = (): MessengerSnapshot => ({ status: 'loading', theme: null, features: NO_FEATURES, badges: { chats: null, missedCalls: null, inbox: null }, teamOnline: null, call: null, history: null, historyCursor: null, query: '', calls: null, callsCursor: null, filter: 'all', inbox: null, inboxSignIn: false, pins: [], tickets: null, ticketsCursor: null, ticketsFailed: false, ticketsChanged: 0 });
const OVERVIEW = 'subscription { chatOverview }';
const signInNeeded = (e: unknown) => e instanceof ChatProblem && (e.message === 'identity_required' || e.message === 'device_proof_required');
const count = (v: unknown) => (typeof v === 'number' ? v : null);

const article = (a: Partial<HelpArticle>): HelpArticle => ({ id: a.id ?? '', title: a.title ?? '', topic: a.topic ?? '', summary: a.summary ?? '', steps: a.steps ?? [], body: a.body ?? [] });

export const visibleTabs = (f: Features, help: boolean): Tab[] => {
  const shown: Record<Tab, boolean> = { chats: f.chats, calls: f.calls && f.history, updates: f.inbox, help: f.help && help };
  const tabs = f.tabs.order.filter((t) => shown[t]);
  return tabs.length ? tabs : ['chats'];
};

export class MessengerData {
  snapshot = empty();
  readonly chat: FtEngageChat;
  private readonly listeners = new Set<(s: MessengerSnapshot) => void>();
  private readonly options: MessengerDataOptions;
  private readonly dirty = new Set<string>();
  private later: ReturnType<typeof setTimeout> | null = null;
  private teamStale: ReturnType<typeof setTimeout> | null = null;
  private agentsStale: ReturnType<typeof setTimeout> | null = null;
  private stopOverview: (() => void) | null = null;
  private again: ReturnType<typeof setTimeout> | null = null;
  private drops = 0;
  private disposed = false;
  /** The server refused the lists of this customer, whatever else it answers. */
  private listRefused = false;
  private searches = 0;
  link: ChatLink | null = null;

  constructor(chat: FtEngageChat, options: MessengerDataOptions = {}) {
    this.chat = chat;
    this.options = options;
    const m = chat.messenger;
    m.api.messenger = true;
    if (m.liveEndpoint) this.link = new ChatLink(m.liveEndpoint, () => m.api.token, m.openSocket, m.seal);
  }

  subscribe(fn: (s: MessengerSnapshot) => void): () => void {
    this.listeners.add(fn);
    fn(this.snapshot);
    return () => this.listeners.delete(fn);
  }

  private set(patch: Partial<MessengerSnapshot>) {
    if (this.disposed) return;
    this.snapshot = { ...this.snapshot, ...patch };
    if (this.listRefused && this.snapshot.status === 'ready') this.snapshot = { ...this.snapshot, status: 'signin' };
    for (const fn of this.listeners) fn(this.snapshot);
  }

  async start(): Promise<void> {
    await this.loadPins();
    await this.chat.refresh();
    await this.loadState();
    await this.pushTour();
    this.listen();
  }

  /** Reads everything again, for the "Try again" button. */
  async reload(): Promise<void> {
    await this.chat.refresh();
    await this.loadState();
    if (this.snapshot.features.history) await this.loadHistory();
  }

  private listen() {
    this.stopOverview?.();
    this.stopOverview = null;
    if (!this.link || this.disposed || !this.chat.messenger.api.token) return;
    this.stopOverview = this.link.subscribe(
      OVERVIEW,
      {},
      (d) => {
        this.drops = 0;
        const changed = (d.chatOverview as { changed?: unknown } | undefined)?.changed;
        if (Array.isArray(changed)) this.overview(changed.filter((a): a is string => typeof a === 'string'));
      },
      () => {
        if (this.disposed) return;
        if (this.again) clearTimeout(this.again);
        this.again = setTimeout(() => this.listen(), Math.min(60_000, 3000 * 2 ** this.drops++));
      },
    );
  }

  overview(changed: string[]): void {
    for (const area of changed) this.dirty.add(area);
    const shared = changed.every((a) => a === 'settings' || a === 'presence');
    if (this.later) clearTimeout(this.later);
    const wait = shared ? (this.options.jitter?.() ?? Math.random() * 3000) : 0;
    this.later = setTimeout(() => void this.apply(), wait);
  }

  private async apply() {
    if (this.disposed || !this.dirty.size) return;
    const areas = new Set(this.dirty);
    this.dirty.clear();
    if (areas.has('settings') && (this.chat.messenger.api.paused || this.snapshot.status === 'paused')) {
      await this.chat.reopen();
      this.listen();
      for (const a of ['chats', 'calls', 'inbox', 'tour']) areas.add(a);
    }
    await this.loadState();
    const f = this.snapshot.features;
    if (areas.has('chats')) {
      if (f.history) await this.loadHistory();
      await this.chat.refresh();
    }
    if (areas.has('calls') && f.calls && f.history) await this.loadCalls();
    if (areas.has('inbox') && f.inbox) await this.loadInbox();
    if (areas.has('tickets') && f.tickets) {
      this.set({ ticketsChanged: this.snapshot.ticketsChanged + 1 });
      if (this.snapshot.tickets) await this.loadTickets();
    }
    if (areas.has('tour')) await this.pushTour();
  }

  private async guard(work: () => Promise<void>): Promise<void> {
    try {
      await work();
      if (['offline', 'loading', 'signin'].includes(this.snapshot.status)) this.set({ status: 'ready' });
    } catch (e) {
      if (e instanceof ChatPaused) this.set({ status: 'paused' });
      else if (signInNeeded(e)) {
        this.listRefused = true;
        this.set({ status: 'signin' });
      } else if (e instanceof ChatProblem && e.message.endsWith('_off')) await this.loadState();
      else if (e instanceof ChatProblem && (e.status === 404 || e.status === 501)) this.set({ status: 'ready' });
      else this.set({ status: 'offline' });
    }
  }

  private call(method: string, path: string, body?: unknown) {
    return this.chat.messenger.api.call(method, path, body);
  }

  async loadState(): Promise<void> {
    try {
      this.applyState(await this.call('GET', '/v1/chat/state'));
    } catch (e) {
      const api = this.chat.messenger.api;
      if (e instanceof ChatPaused) this.set({ status: 'paused' });
      else if (signInNeeded(e)) this.set({ status: 'signin' });
      else if (e instanceof ChatProblem && api.token) {
        if (api.raw.features) this.applyState(api.raw);
        this.set({ status: e.status >= 500 ? 'offline' : 'ready' });
      } else this.set({ status: 'offline' });
    }
  }

  private applyState(j: Record<string, unknown>) {
    const f = j.features as Partial<Features> | undefined;
    const b = j.badges as Partial<Badges> | undefined;
    const team = j.team as { online?: unknown } | undefined;
    this.set({
      status: j.state === 'paused' ? 'paused' : 'ready',
      ...(j.theme ? { theme: j.theme as ChatTheme } : {}),
      ...(f ? { features: { ...NO_FEATURES, ...f } } : {}),
      ...(b ? { badges: { chats: count(b.chats), missedCalls: count(b.missedCalls), inbox: count(b.inbox) } } : {}),
      ...('call' in j ? { call: (j.call as ActiveCall | null) ?? null } : {}),
      teamOnline: typeof team?.online === 'boolean' ? team.online : null,
    });
    if (this.teamStale) clearTimeout(this.teamStale);
    if (this.snapshot.teamOnline !== null) this.teamStale = setTimeout(() => this.set({ teamOnline: null }), this.options.presenceMs ?? 90_000);
  }

  loadHistory(query = this.snapshot.query, more = false): Promise<void> {
    return this.guard(async () => {
      const q = new URLSearchParams({ ...(query ? { q: query } : {}), ...(more && this.snapshot.historyCursor ? { cursor: this.snapshot.historyCursor } : {}) }).toString();
      const asked = ++this.searches;
      const j = await this.call('GET', `/v1/chat/history${q ? `?${q}` : ''}`);
      if (asked !== this.searches) return;
      const chats = (j.chats as HistoryItem[] | undefined) ?? [];
      this.listRefused = false;
      this.set({ query, history: more ? [...(this.snapshot.history ?? []), ...chats] : chats, historyCursor: (j.nextCursor as string | null) ?? null });
      if (this.agentsStale) clearTimeout(this.agentsStale);
      this.agentsStale = setTimeout(() => this.set({ history: this.snapshot.history?.map((h) => ({ ...h, agentOnline: null })) ?? null }), this.options.presenceMs ?? 90_000);
    });
  }

  /** Silences one chat on this device. Shown at once and put back if refused. */
  async setMuted(conversationId: string, muted: boolean): Promise<boolean> {
    const show = (on: boolean) => {
      const rest = (this.snapshot.features.mutedChats ?? []).filter((id) => id !== conversationId);
      this.set({ features: { ...this.snapshot.features, mutedChats: on ? [...rest, conversationId] : rest } });
    };
    show(muted);
    try {
      await this.call('PUT', `/v1/chat/conversations/${encodeURIComponent(conversationId)}/mute`, { muted });
      return true;
    } catch {
      show(!muted);
      return false;
    }
  }

  /** Asks for a copy by email. Returns the line to show the customer. */
  async emailChat(conversationId: string): Promise<string> {
    try {
      await this.call('POST', `/v1/chat/conversations/${encodeURIComponent(conversationId)}/email`, {});
      return 'Sent. Check your email.';
    } catch (e) {
      const code = e instanceof ChatProblem ? e.message : '';
      if (code === 'no_email') return 'There is no email address on your account.';
      if (code === 'rate_limited') return 'A copy was sent a little while ago. Try again later.';
      return 'The copy could not be sent.';
    }
  }

  /** The Help tab fed by the articles the team published, for an app with no source of its own. */
  readonly servedHelp: HelpSource = {
    search: async (query) => {
      const j = await this.call('GET', `/v1/chat/help${query ? `?${new URLSearchParams({ q: query })}` : ''}`);
      return ((query ? j.articles : j.mostRead) as Array<Partial<HelpArticle>> | undefined ?? []).map(article);
    },
    article: async (id) => article((await this.call('GET', `/v1/chat/help/${encodeURIComponent(id)}`)) as Partial<HelpArticle>),
    helpful: (id, helpful) => void this.call('POST', `/v1/chat/help/${encodeURIComponent(id)}/feedback`, { helpful }).catch(() => undefined),
  };

  loadCalls(filter = this.snapshot.filter, more = false): Promise<void> {
    return this.guard(async () => {
      if (filter !== this.snapshot.filter) this.set({ filter, calls: [] });
      const q = new URLSearchParams({ filter, ...(more && this.snapshot.callsCursor ? { cursor: this.snapshot.callsCursor } : {}) });
      const j = await this.call('GET', `/v1/chat/calls?${q}`);
      if (this.snapshot.filter !== filter) return;
      const calls = (j.calls as CallItem[] | undefined) ?? [];
      this.listRefused = false;
      this.set({ calls: more ? [...(this.snapshot.calls ?? []), ...calls] : calls, callsCursor: (j.nextCursor as string | null) ?? null });
    });
  }

  seeCalls(): Promise<void> {
    return this.guard(async () => {
      if (!this.snapshot.badges.missedCalls) return;
      await this.call('POST', '/v1/chat/calls/seen', {});
      this.set({ badges: { ...this.snapshot.badges, missedCalls: 0 } });
    });
  }

  async loadTickets(more = false): Promise<void> {
    if (this.snapshot.ticketsFailed) this.set({ ticketsFailed: false });
    try {
      const q = more && this.snapshot.ticketsCursor ? `?${new URLSearchParams({ cursor: this.snapshot.ticketsCursor })}` : '';
      const j = await this.call('GET', `/v1/chat/tickets${q}`);
      const tickets = (j.tickets as TicketItem[] | undefined) ?? [];
      this.set({ tickets: more ? [...(this.snapshot.tickets ?? []), ...tickets] : tickets, ticketsCursor: (j.nextCursor as string | null) ?? null });
    } catch (e) {
      if (e instanceof ChatProblem && e.message === 'tickets_off') await this.loadState();
      else this.set({ ticketsFailed: true });
    }
  }

  /** One ticket with its timeline, or null when it cannot be read now. */
  async ticket(id: string): Promise<TicketItem | null> {
    try {
      return (await this.call('GET', `/v1/chat/tickets/${encodeURIComponent(id)}`)) as unknown as TicketItem;
    } catch {
      return null;
    }
  }

  loadInbox(): Promise<void> {
    return this.guard(async () => {
      try {
        this.set({ inbox: parseInbox(await this.call('GET', '/v1/chat/inbox')).messages, inboxSignIn: false });
      } catch (e) {
        if (!signInNeeded(e) || !this.chat.messenger.api.token) throw e;
        this.set({ inbox: [], inboxSignIn: true });
      }
    });
  }

  readInbox(ids: string[]): Promise<void> {
    if (!ids.length) return Promise.resolve();
    const inbox = (this.snapshot.inbox ?? []).map((m) => (ids.includes(m.id) ? { ...m, read: true } : m));
    const badges = this.snapshot.badges;
    this.set({ inbox, badges: { ...badges, inbox: badges.inbox === null ? null : inbox.filter((m) => !m.read).length } });
    return this.guard(async () => {
      for (let i = 0; i < ids.length; i += 100) await this.call('POST', '/v1/chat/inbox/read', { ids: ids.slice(i, i + 100) });
    });
  }

  private pinsKey() {
    return `messenger.pins.${this.chat.messenger.userId ?? ''}`;
  }

  private async loadPins(): Promise<void> {
    try {
      const raw = await this.chat.messenger.store.get(this.pinsKey());
      const pins = raw ? (JSON.parse(raw) as unknown) : [];
      if (Array.isArray(pins)) this.set({ pins: pins.filter((p): p is string => typeof p === 'string') });
    } catch {
      return;
    }
  }

  /** Keeps a chat at the top of the list on this device. */
  async togglePin(conversationId: string): Promise<void> {
    const had = this.snapshot.pins.includes(conversationId);
    const pins = had ? this.snapshot.pins.filter((p) => p !== conversationId) : [...this.snapshot.pins, conversationId];
    this.set({ pins });
    await this.chat.messenger.store.set(this.pinsKey(), JSON.stringify(pins));
  }

  private tourKey() {
    return `messenger.tour.${this.chat.messenger.userId ?? ''}`;
  }

  async saveTour(status: 'completed' | 'skipped', step: number): Promise<void> {
    await this.chat.messenger.store.set(this.tourKey(), JSON.stringify({ version: this.snapshot.features.walkthrough.version, status, step, synced: false }));
    await this.pushTour();
  }

  private async tour() {
    const raw = await this.chat.messenger.store.get(this.tourKey());
    return raw ? (JSON.parse(raw) as { version: number; status: string; step: number; synced: boolean }) : null;
  }

  private async pushTour() {
    const t = await this.tour();
    if (!t || t.synced) return;
    try {
      await this.call('PUT', '/v1/chat/tour', { version: t.version, status: t.status, step: t.step });
      await this.chat.messenger.store.set(this.tourKey(), JSON.stringify({ ...t, synced: true }));
    } catch {
      return;
    }
  }

  async tourDue(): Promise<boolean> {
    const w = this.snapshot.features.walkthrough;
    if (!w.on || w.done) return false;
    const t = await this.tour();
    return !t || t.version < w.version;
  }

  dispose(): void {
    this.disposed = true;
    for (const t of [this.later, this.teamStale, this.agentsStale, this.again]) if (t) clearTimeout(t);
    this.stopOverview?.();
  }
}
