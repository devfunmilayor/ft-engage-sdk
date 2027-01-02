import { isSealed, sealedFetch } from '../sealed_fetch.ts';
import { xhrPut } from './put.ts';
import { sealRequired } from '../seal_policy.ts';
import type { SealPolicy } from '../seal_policy.ts';
import type { KeyValueStorage } from '../storage.ts';
import { MemoryStorage } from '../storage.ts';
import { deviceSecret, storedDeviceSecret } from '../device_secret.ts';
import type { Socket } from '../live_link.ts';
import { ChatApi, ChatPaused, ChatProblem } from './api.ts';

/** The server will never take this message (too long, chat ended, switched off): drop it rather than retry forever.
 * Storage refusing an upload link can pass with a fresh link, unless it refused the file itself. */
const permanent = (e: ChatProblem) => e.status >= 400 && e.status < 500 && ![401, 402, 408, 429].includes(e.status) && (e.message !== 'upload_failed' || [400, 413, 415].includes(e.status));

const sessionRefused = (e: unknown): e is ChatProblem => e instanceof ChatProblem && (e.message === 'identity_required' || e.message === 'device_proof_required');
import { ChatLink } from './link.ts';
import { mergeMessages, newClientId } from './merge.ts';
import type { ChatAttachment, ChatConversation, ChatMessage, ChatPut, ChatSnapshot, ChatUser, Fetch } from './types.ts';

export interface ChatOptions extends SealPolicy {
  chatKey: string;
  endpoint: string;
  /** wss://…/v1/graphql/ws; without it the chat still works, refreshing when the screen opens. */
  liveEndpoint?: string;
  storage?: KeyValueStorage;
  installId?: string;
  /** The secret kept with `installId`. Needed when you pass your own `installId`; `FtEngage.chat` passes it for you. */
  deviceSecret?: string;
  user?: ChatUser;
  fetch?: Fetch;
  /** Uploads media and says how much has gone. Used in place of `fetch` for uploads. */
  put?: ChatPut;
  openSocket?: (url: string) => Socket;
}

type Outgoing = { to?: string; clientId: string; kind: ChatMessage['kind']; body: string; replyTo: string | null; at: string; topicId?: string; media?: { bytes: Uint8Array | Blob; type: string; extra: Partial<ChatAttachment> } };

const EVENTS = 'subscription ($c: ID!, $s: Int) { chatEvents(conversationId: $c, since: $s) }';
const TYPING = 'mutation ($c: ID!, $t: Boolean!) { chatTyping(conversationId: $c, typing: $t) }';
const empty = (): ChatSnapshot => ({ status: 'loading', theme: { accent: null, teamName: null, avatarUrl: null, greeting: 'Hi! How can we help?' }, options: { dataSaver: false, blockScreenshots: false }, conversation: null, messages: [], earlier: [], agentTyping: null, hasOlder: false, error: null });

/**
 * The customer's chat with the app's team: offline-first (history cached, messages queued and sent when back),
 * live while the screen is open, and light on data (media goes straight to storage, one socket only while visible).
 */
export class FtEngageChat {
  private snap = empty();
  private readonly listeners = new Set<(s: ChatSnapshot) => void>();
  private outbox: Outgoing[] = [];
  private flushing = false;
  private refused: ChatMessage[] = [];
  private pinned: string | null = null;
  private fresh = false;
  /** Moves on each time the chat on screen is changed, so a slow answer for the last one is dropped. */
  private viewed = 0;
  private draft = `new:${newClientId()}`;
  private retryTimer: ReturnType<typeof setTimeout> | null = null;
  private failures = 0;
  private stopLive: (() => void) | null = null;
  private link: ChatLink | null = null;
  private visible = false;
  private lastTyping = 0;
  private readTimer: ReturnType<typeof setTimeout> | null = null;
  private typingTimer: ReturnType<typeof setTimeout> | null = null;
  private readonly media = new Map<string, string>();
  private disposed = false;

  private readonly api: ChatApi;
  private readonly store: KeyValueStorage;
  private readonly opts: ChatOptions;

  private constructor(api: ChatApi, store: KeyValueStorage, opts: ChatOptions) {
    this.api = api;
    this.store = store;
    this.opts = opts;
  }

  static async start(opts: ChatOptions): Promise<FtEngageChat> {
    const store = opts.storage ?? new MemoryStorage();
    let installId = opts.installId ?? (await store.get('chat.install'));
    if (!installId) {
      installId = `inst_${newClientId()}`;
      await store.set('chat.install', installId);
    }
    const globalFetch = ((url, init) => (globalThis as unknown as { fetch: Fetch }).fetch(url, init)) as Fetch;
    const doFetch: Fetch = opts.fetch && (!sealRequired(opts) || isSealed(opts.fetch)) ? opts.fetch : (sealedFetch(opts.endpoint, (opts.fetch ?? globalFetch) as never, undefined, opts) as unknown as Fetch);
    const api = new ChatApi(opts.endpoint, opts.chatKey, installId, opts.user, doFetch);
    api.put = opts.put ?? (opts.fetch ? undefined : xhrPut());
    api.deviceSecret = opts.deviceSecret ?? (opts.installId ? await storedDeviceSecret(store) : await deviceSecret(store));
    api.notify = (await store.get('chat.notify')) !== '0';
    const chat = new FtEngageChat(api, store, opts);
    chat.snap = { ...chat.snap, notify: api.notify };
    await chat.loadCache();
    void chat.refresh();
    return chat;
  }

  get snapshot(): ChatSnapshot {
    return this.snap;
  }

  /** Calls `fn` now and on every change; returns a function that stops it. */
  subscribe(fn: (s: ChatSnapshot) => void): () => void {
    this.listeners.add(fn);
    fn(this.snap);
    return () => this.listeners.delete(fn);
  }

  private set(patch: Partial<ChatSnapshot>) {
    this.snap = { ...this.snap, ...patch };
    for (const fn of this.listeners) fn(this.snap);
    void this.saveCache();
  }

  /** What is kept on the device belongs to whoever was signed in when it was written. */
  private async forgetOthers() {
    const owner = await this.store.get('chat.owner');
    const user = this.opts.user?.id ?? '';
    if (owner === user) return;
    if (owner) {
      await this.store.remove('chat.cache');
      await this.store.remove('chat.outbox');
    }
    await this.store.set('chat.owner', user);
  }

  private async loadCache() {
    await this.forgetOthers();
    const raw = await this.store.get('chat.cache');
    const outbox = await this.store.get('chat.outbox');
    if (outbox) this.outbox = JSON.parse(outbox) as Outgoing[];
    if (raw) {
      const c = JSON.parse(raw) as Pick<ChatSnapshot, 'conversation' | 'messages' | 'earlier' | 'theme'>;
      // The conversation first: it says what is waiting for it.
      this.snap = { ...this.snap, ...c };
      this.snap = { ...this.snap, messages: mergeMessages(c.messages, this.pendingMessages()) };
    } else if (this.outbox.length) {
      this.snap = { ...this.snap, messages: this.pendingMessages() };
    }
  }

  private async saveCache() {
    const { conversation, earlier, theme } = this.snap;
    await this.store.set('chat.cache', JSON.stringify({ conversation, earlier, theme, messages: this.snap.messages.filter((m) => !m.pending && !m.failed).slice(-200) }));
  }

  private localMessage(o: Outgoing, refused = false): ChatMessage {
    return { id: o.clientId, seq: 0, kind: o.kind, author: 'customer', authorName: null, body: o.body, replyTo: o.replyTo, attachment: o.media ? ({ key: '', mime: o.media.type, size: 0, ...o.media.extra } as ChatAttachment) : null, masked: false, deleted: false, meta: null, clientId: o.clientId, at: o.at, pending: !refused, failed: refused || this.failures > 0 };
  }

  /** What is still to go into a chat that is about to be shown. */
  private waitingFor(id: string): ChatMessage[] {
    return [...this.refused, ...this.outbox.filter((o) => !o.to || o.to === id).map((o) => this.localMessage(o))];
  }

  /** Where a message written now belongs. */
  private target(): string {
    const c = this.snap.conversation;
    if (c && c.state !== 'ended') return c.id;
    return !c && this.pinned ? this.pinned : this.draft;
  }

  private here(to: string | undefined): boolean {
    return !to || to === this.target() || (to.startsWith('new:') && !this.snap.conversation && !this.pinned);
  }

  private pendingMessages(): ChatMessage[] {
    return [...this.refused, ...this.outbox.filter((o) => this.here(o.to)).map((o) => this.localMessage(o))];
  }

  /** Opens the session, catches up on what is new, and sends anything queued. */
  async refresh(): Promise<void> {
    const viewed = this.viewed;
    try {
      const s = await this.api.open();
      if (s.state === 'paused') {
        this.stopSocket();
        this.set({ status: 'paused', theme: s.theme });
        return;
      }
      const known = this.snap.conversation && this.snap.conversation.state !== 'ended' ? this.snap.conversation : null;
      const current = this.pinned ? (s.conversations.find((c) => c.id === this.pinned) ?? this.snap.conversation) : (known ?? (this.fresh ? null : (s.conversations.find((c) => c.state !== 'ended') ?? null)));
      const earlier = s.conversations.filter((c) => c.state === 'ended' && c.id !== current?.id);
      this.set({ status: 'ready', theme: s.theme, options: s.options, earlier: earlier.length ? earlier : this.snap.earlier, error: null });
      if (current && viewed === this.viewed) {
        const since = this.snap.conversation?.id === current.id ? this.snap.conversation.lastSeq : 0;
        const page = await this.api.messages(current.id, { since }).catch((e: unknown) => {
          if (e instanceof ChatProblem && e.message === 'history_off') return null;
          throw e;
        });
        const reread = page && since ? await this.reactionsReread(current.id, since) : [];
        if (page && viewed === this.viewed) this.set({ conversation: page.conversation, messages: mergeMessages(since ? this.snap.messages : [], [...reread, ...page.messages, ...this.pendingMessages()]), hasOlder: since === 0 && (page.messages[0]?.seq ?? 1) > 1 });
      }
      if (this.visible) this.goLive();
      await this.flush();
    } catch (e) {
      if (e instanceof ChatPaused) this.set({ status: e.state === 'off' ? 'off' : 'paused' });
      else if (sessionRefused(e)) this.set({ status: 'off', error: e.message });
      else this.set({ status: 'offline' });
    }
  }

  /** A reaction changes a message already held, which asking for newer ones never brings back. */
  private async reactionsReread(conversationId: string, held: number): Promise<ChatMessage[]> {
    if (!this.snap.messages.some((m) => m.reactions)) return [];
    try {
      return (await this.api.messages(conversationId, { before: held + 1 })).messages;
    } catch {
      return [];
    }
  }

  private replace(next: ChatMessage): void {
    if (this.snap.messages.some((m) => m.id === next.id)) this.set({ messages: this.snap.messages.map((m) => (m.id === next.id ? next : m)) });
  }

  /** Puts the customer's reaction on a message, or takes it off with null. Shown at once and put back if refused. */
  async react(messageId: string, emoji: string | null): Promise<boolean> {
    const before = this.snap.messages.find((m) => m.id === messageId);
    if (!before || before.pending || before.failed) return false;
    this.replace({ ...before, reactions: [...(emoji ? [{ emoji, by: 'customer' as const }] : []), ...(before.reactions ?? []).filter((r) => r.by !== 'customer')] });
    try {
      const out = await this.api.call(emoji ? 'PUT' : 'DELETE', `/v1/chat/messages/${encodeURIComponent(messageId)}/reaction`, emoji ? { emoji } : undefined);
      if (out.message) this.replace(out.message as ChatMessage);
      return true;
    } catch {
      this.replace(before);
      return false;
    }
  }

  /** Call when the chat screen appears: connects the live socket and marks messages read. */
  show(): void {
    this.visible = true;
    void this.refresh();
    this.seen();
  }

  /** Call when the chat screen goes away: the socket closes; push brings the person back. */
  hide(): void {
    this.visible = false;
    if (this.snap.screen === 'on') return;
    this.stopLive?.();
    this.stopLive = null;
  }

  private get wantLive(): boolean {
    return this.visible || this.snap.screen === 'on';
  }

  private goLive() {
    const c = this.snap.conversation;
    if (this.snap.status === 'paused' || this.snap.status === 'off') return;
    if (!this.opts.liveEndpoint || !c || c.state === 'ended' || this.stopLive) return;
    this.link ??= new ChatLink(this.opts.liveEndpoint, () => this.api.token, this.opts.openSocket, this.opts);
    this.stopLive = this.link.subscribe(EVENTS, { c: c.id, s: c.lastSeq }, (d) => this.onEvent(d.chatEvents as Record<string, unknown>), () => {
      this.stopLive = null;
      if (this.wantLive && !this.disposed) setTimeout(() => this.wantLive && this.goLive(), 3000);
    });
  }

  private onEvent(e: Record<string, unknown>) {
    const c = this.snap.conversation;
    switch (e.type) {
      case 'sync':
        this.set({ conversation: e.conversation as ChatConversation, messages: mergeMessages(this.snap.messages, e.messages as ChatMessage[]) });
        break;
      case 'message': {
        const m = e.message as ChatMessage;
        const oldest = this.snap.messages[0]?.seq ?? 0;
        if (this.snap.hasOlder && oldest > 0 && m.seq < oldest) break;
        this.set({ messages: mergeMessages(this.snap.messages, [m]), agentTyping: m.author === 'agent' || m.author === 'bot' ? null : this.snap.agentTyping, conversation: c && m.seq > c.lastSeq ? { ...c, lastSeq: m.seq } : c });
        if (this.visible) this.seen();
        break;
      }
      case 'cursor':
        if (c) this.set({ conversation: { ...c, customerDeliveredSeq: Number(e.customerDeliveredSeq), customerReadSeq: Number(e.customerReadSeq), agentReadSeq: Number(e.agentReadSeq) } });
        break;
      case 'typing':
        if (this.typingTimer) clearTimeout(this.typingTimer);
        this.set({ agentTyping: e.on ? String(e.name ?? (!c || c.state === 'bot' ? 'AI assistant' : (c.agentName ?? 'The team'))) : null });
        if (e.on) this.typingTimer = setTimeout(() => this.set({ agentTyping: null }), 6000);
        break;
      case 'conversation': {
        const next = e.conversation as ChatConversation;
        this.set({ conversation: next, agentTyping: c && c.state !== next.state ? null : this.snap.agentTyping });
        if ((e.conversation as ChatConversation).state === 'ended') {
          this.set({ screen: null, point: null });
          this.hide();
        }
        break;
      }
      case 'screen':
        this.onScreen(String(e.action ?? ''), String(e.data ?? ''));
        break;
    }
  }

  private stopSocket() {
    this.stopLive?.();
    this.stopLive = null;
  }

  private switchTo(conversation: ChatConversation | null) {
    this.viewed += 1;
    this.stopSocket();
    this.set({ conversation, messages: conversation ? [] : this.pendingMessages(), hasOlder: false, agentTyping: null });
  }

  /** Shows one chat from the history. */
  async view(conversationId: string): Promise<void> {
    this.pinned = conversationId;
    this.fresh = false;
    if (this.snap.conversation?.id === conversationId) return this.refresh();
    this.switchTo(null);
    try {
      const page = await this.api.messages(conversationId, {});
      if (!page.conversation || this.pinned !== conversationId) return;
      this.switchTo(page.conversation);
      this.set({ status: 'ready', messages: mergeMessages(page.messages, this.pendingMessages()), hasOlder: (page.messages[0]?.seq ?? 1) > 1 });
      if (this.visible) {
        this.seen();
        this.goLive();
      }
    } catch (e) {
      this.set({ status: e instanceof ChatPaused ? 'paused' : 'offline' });
    }
  }

  openNewConversation(): void {
    this.pinned = null;
    this.fresh = true;
    this.draft = `new:${newClientId()}`;
    this.switchTo(null);
  }

  leaveView(): void {
    this.pinned = null;
    this.fresh = false;
  }

  /** What the messenger needs from this chat: its API, storage and live endpoint. */
  get messenger() {
    return { api: this.api, store: this.store, liveEndpoint: this.opts.liveEndpoint, openSocket: this.opts.openSocket, seal: this.opts as SealPolicy, userId: this.opts.user?.id ?? null };
  }

  async reopen(): Promise<void> {
    await this.api.open(true).catch(() => undefined);
    await this.refresh();
  }

  private queue(o: Outgoing) {
    this.outbox.push(o);
    void this.store.set('chat.outbox', JSON.stringify(this.outbox.filter((x) => !x.media)));
    this.set({ messages: mergeMessages(this.snap.messages, this.pendingMessages()) });
    void this.flush();
  }

  /** Sends text. Works offline: it shows at once with a clock and goes when the network is back. */
  send(text: string, options: { replyTo?: string | null; topicId?: string } = {}): void {
    const body = text.trim();
    if (!body || this.snap.conversation?.state === 'ended') return;
    this.queue({ to: this.target(), clientId: newClientId(), kind: 'text', body, replyTo: options.replyTo ?? null, at: new Date().toISOString(), ...(options.topicId ? { topicId: options.topicId } : {}) });
  }

  /** Sends a picture, voice note or PDF that the screen already compressed (see the chat widgets). */
  sendMedia(kind: 'image' | 'voice' | 'file', bytes: Uint8Array | Blob, type: string, extra: Partial<ChatAttachment> = {}, caption = '', replyTo: string | null = null): void {
    this.queue({ to: this.target(), clientId: newClientId(), kind, body: caption.trim(), replyTo, at: new Date().toISOString(), media: { bytes, type, extra } });
  }

  /** Steps of five, so a large file does not redraw the chat for every packet. */
  private uploaded(clientId: string, fraction: number) {
    const percent = Math.min(100, Math.floor((fraction * 100) / 5) * 5);
    if (this.snap.upload?.clientId !== clientId || this.snap.upload.percent !== percent) this.set({ upload: { clientId, percent } });
  }

  private async flush(): Promise<void> {
    if (this.flushing || this.snap.status === 'paused' || this.snap.status === 'off') return;
    this.flushing = true;
    try {
      while (this.outbox.length) {
        const o = this.outbox[0]!;
        let attachment: Record<string, unknown> | undefined;
        const shown = this.snap.conversation;
        let conversationId: string | null;
        if (!o.to) conversationId = shown && shown.state !== 'ended' ? shown.id : null;
        else conversationId = o.to.startsWith('new:') || (o.to === shown?.id && shown.state === 'ended') ? null : o.to;
        await this.api.open();
        let out: Awaited<ReturnType<ChatApi['send']>>;
        try {
          if (o.media) {
            const up = await this.api.upload(conversationId, o.kind, o.media.type, o.media.bytes, (fraction) => this.uploaded(o.clientId, fraction));
            this.set({ upload: null });
            conversationId = up.conversationId;
            attachment = { ...o.media.extra, key: up.key };
          }
          out = await this.api.send({ ...(conversationId ? { conversationId } : o.topicId ? { topicId: o.topicId } : {}), clientId: o.clientId, kind: o.kind, body: o.body, replyTo: this.storedId(o.replyTo), ...(attachment ? { attachment } : {}) });
        } catch (e) {
          // The team ended that chat while this waited: it starts the next one.
          if (e instanceof ChatProblem && e.message === 'chat_ended' && conversationId) {
            o.to = `new:${o.clientId}`;
            continue;
          }
          if (!(e instanceof ChatProblem) || !permanent(e)) throw e;
          this.outbox.shift();
          await this.store.set('chat.outbox', JSON.stringify(this.outbox.filter((x) => !x.media)));
          this.refused.push(this.localMessage(o, true));
          this.set({ error: e.message, messages: mergeMessages(this.snap.messages.filter((m) => m.clientId !== o.clientId), this.pendingMessages()) });
          if (e.status === 409) void Promise.resolve().then(() => this.refresh());
          continue;
        }
        const onScreen = this.here(o.to);
        this.outbox.shift();
        // What was queued behind it for the same new chat follows it there.
        if (o.to?.startsWith('new:')) {
          for (const next of this.outbox) if (next.to === o.to) next.to = out.conversation.id;
          if (this.draft === o.to) this.draft = `new:${newClientId()}`;
        }
        await this.store.set('chat.outbox', JSON.stringify(this.outbox.filter((x) => !x.media)));
        if (!onScreen) continue;
        const fresh = this.snap.conversation?.id !== out.conversation.id;
        this.set({ conversation: out.conversation, messages: mergeMessages(fresh ? this.waitingFor(out.conversation.id) : this.snap.messages, out.messages), ...(out.conduct ? { conduct: out.conduct } : {}) });
        if (fresh && this.visible) this.goLive();
      }
      this.failures = 0;
    } catch (e) {
      if (e instanceof ChatPaused) this.set({ status: 'paused' });
      else if (sessionRefused(e)) this.set({ status: 'off', error: e.message });
      else {
        this.failures += 1;
        this.set({ status: 'offline', messages: mergeMessages(this.snap.messages, this.pendingMessages()) });
        if (this.retryTimer) clearTimeout(this.retryTimer);
        if (!this.disposed) this.retryTimer = setTimeout(() => void this.refresh(), Math.min(60_000, 1000 * 2 ** this.failures));
      }
    } finally {
      this.flushing = false;
      if (this.snap.upload) this.set({ upload: null });
    }
  }

  /** Feeds one live event as the socket would. For tests. */
  debugLiveEvent(e: Record<string, unknown>): void {
    this.onEvent(e);
  }

  private onScreen(action: string, data: string) {
    if (action === 'ask') this.set({ screen: 'asked', screenAskedBy: data || null });
    else if (action === 'on') this.set({ screen: 'on' });
    else if (action === 'declined' || action === 'stopped' || action === 'withdrawn') {
      this.set({ screen: null, point: null, highlight: null });
      if (!this.visible) this.hide();
    } else if (action === 'highlight') {
      const [x, y, w, h] = data.split(',').map(Number);
      if ([x, y, w, h].every(Number.isFinite)) this.set({ highlight: { x: x!, y: y!, w: w!, h: h! } });
    } else if (action === 'clear') {
      this.set({ highlight: null, point: null });
    } else if (action === 'agent_on') {
      if (this.showsAgentScreen) void this.viewing();
    } else if (action === 'agent_frame') {
      if (data.startsWith('data:image/')) this.set({ agentFrame: data });
    } else if (action === 'agent_off') {
      this.set({ agentFrame: null });
    } else if (action === 'point') {
      const [x, y] = data.split(',').map(Number);
      if (Number.isFinite(x) && Number.isFinite(y)) this.set({ point: { x: x!, y: y!, at: Date.now() } });
    }
  }

  /** Answers the team's ask to see this app's screen. Only the app is shared, masked like replay, never the device. */
  async answerScreenShare(accept: boolean, tools: string[] = []): Promise<void> {
    const c = this.snap.conversation;
    if (!c || this.snap.screen !== 'asked') return;
    this.set({ screen: accept ? 'on' : null });
    try {
      await this.api.call('POST', '/v1/chat/screen', { conversationId: c.id, action: accept ? 'accept' : 'decline', ...(accept && tools.length ? { tools } : {}) });
      if (accept) this.goLive();
    } catch {
      this.set({ screen: null });
    }
  }

  /** Set by a screen that can show the team member's screen; only then is the team told it is being watched. */
  showsAgentScreen = false;

  private async viewing(): Promise<void> {
    const c = this.snap.conversation;
    if (c) await this.api.call('POST', '/v1/chat/screen', { conversationId: c.id, action: 'viewing' }).catch(() => undefined);
  }

  /** The customer offers to show this app's screen; `tools` is what the team may draw on it. */
  async shareScreen(tools: string[] = []): Promise<void> {
    const c = this.snap.conversation;
    if (!c || c.state === 'ended' || this.snap.screen === 'on') return;
    if (this.snap.screen !== 'asked') {
      try {
        await this.api.call('POST', '/v1/chat/screen', { conversationId: c.id, action: 'offer' });
      } catch {
        this.set({ error: 'screen_offer_failed' });
        return;
      }
      this.set({ screen: 'asked' });
    }
    await this.answerScreenShare(true, tools);
  }

  /** Clears the foul language notice after the customer has seen it. */
  dismissConduct(): void {
    if (this.snap.conduct) this.set({ conduct: null });
  }

  /** Stops sharing the screen; the team sees how long it lasted. */
  async stopScreenShare(): Promise<void> {
    const c = this.snap.conversation;
    if (!c || !this.snap.screen) return;
    this.set({ screen: null, point: null, highlight: null });
    if (!this.visible) this.hide();
    await this.api.call('POST', '/v1/chat/screen', { conversationId: c.id, action: 'stop' }).catch(() => undefined);
  }

  /** Sends one masked frame while sharing (`data:image/png;base64,…`). Never throws; false when it was not taken. */
  async sendScreenFrame(dataUrl: string): Promise<boolean> {
    const c = this.snap.conversation;
    if (!c || this.snap.screen !== 'on') return false;
    try {
      await this.api.call('POST', '/v1/chat/screen/frame', { conversationId: c.id, frame: dataUrl });
      return true;
    } catch (e) {
      if (e instanceof ChatProblem && e.status === 409) this.set({ screen: null });
      return false;
    }
  }

  /** A reply to a message that was still sending points at its stored copy; anything else not stored is dropped. */
  private storedId(id: string | null): string | null {
    if (!id) return null;
    const m = this.snap.messages.find((x) => !x.pending && !x.failed && (x.id === id || x.clientId === id));
    return m ? m.id : null;
  }

  /** The customer's "Chat notifications" switch, kept on this device. Off: replies do not push to this device. */
  async setNotifications(on: boolean): Promise<void> {
    await this.store.set('chat.notify', on ? '1' : '0');
    this.api.notify = on;
    this.set({ notify: on });
    await this.api.open(true).catch(() => undefined);
  }

  /** Call as the person types; the team sees "typing", at most one signal every 3 seconds. */
  typing(): void {
    const c = this.snap.conversation;
    if (!c || c.state === 'ended' || !this.link || Date.now() - this.lastTyping < 3000) return;
    this.lastTyping = Date.now();
    void this.link.request(TYPING, { c: c.id, t: true }).catch(() => undefined);
  }

  /** Marks everything shown as read (the screen is open and scrolled to the newest message). */
  seen(): void {
    const c = this.snap.conversation;
    const last = this.snap.messages.filter((m) => !m.pending && m.author !== 'customer').reduce((n, m) => Math.max(n, m.seq), 0);
    if (!c || last <= c.customerReadSeq) return;
    if (this.readTimer) clearTimeout(this.readTimer);
    this.readTimer = setTimeout(() => void this.api.call('POST', '/v1/chat/read', { conversationId: c.id, seq: last }).catch(() => undefined), 1000);
  }

  private async onConversation(path: string, body: Record<string, unknown> = {}) {
    const c = this.snap.conversation;
    if (!c) return;
    try {
      const out = await this.api.call('POST', path, { conversationId: c.id, ...body });
      if (out.conversation) this.set({ conversation: out.conversation as ChatConversation });
    } catch (e) {
      this.set({ error: (e as Error).message });
    }
  }

  talkToPerson = () => this.onConversation('/v1/chat/handoff');
  end = () => this.onConversation('/v1/chat/end');
  rate = (rating: number, comment?: string) => this.onConversation('/v1/chat/rating', { rating, ...(comment ? { comment } : {}) });
  /** Tells the team about a screenshot or screen recording; the native screens call this for you. */
  captured = (event: 'screenshot' | 'recording_started' | 'recording_stopped') => this.onConversation('/v1/chat/capture', { event });

  /** Stops timers and the socket; call when the app no longer needs chat (tests, sign-out). */
  dispose(): void {
    this.hide();
    for (const t of [this.retryTimer, this.readTimer, this.typingTimer]) if (t) clearTimeout(t);
    this.retryTimer = this.readTimer = this.typingTimer = null;
    this.listeners.clear();
    this.disposed = true;
  }

  /** Leaves an ended chat behind; the next message starts a new one. */
  startNewChat(): void {
    const c = this.snap.conversation;
    if (!c || c.state !== 'ended') return;
    this.refused = [];
    this.viewed += 1;
    this.draft = `new:${newClientId()}`;
    this.set({ earlier: [c, ...this.snap.earlier.filter((x) => x.id !== c.id)], conversation: null, messages: [] });
  }

  async remove(messageId: string): Promise<void> {
    if (this.refused.some((m) => m.id === messageId)) {
      this.refused = this.refused.filter((m) => m.id !== messageId);
      this.set({ messages: this.snap.messages.filter((m) => m.id !== messageId) });
      return;
    }
    await this.api.call('DELETE', `/v1/chat/messages/${encodeURIComponent(messageId)}`).catch((e: Error) => this.set({ error: e.message }));
  }

  async loadOlder(): Promise<void> {
    const c = this.snap.conversation;
    const first = this.snap.messages.find((m) => !m.pending && !m.failed);
    if (!c || !first || !this.snap.hasOlder) return;
    const page = await this.api.messages(c.id, { before: first.seq });
    this.set({ messages: mergeMessages(page.messages, this.snap.messages), hasOlder: Boolean(page.more) });
  }

  /** A 15-minute link to a picture or voice note, cached while it is valid. */
  async mediaUrl(key: string): Promise<string | null> {
    if (!key) return null;
    const hit = this.media.get(key);
    if (hit) return hit;
    try {
      const url = await this.api.mediaUrl(key);
      this.media.set(key, url);
      const expire = setTimeout(() => this.media.delete(key), 12 * 60_000);
      (expire as { unref?: () => void }).unref?.();
      return url;
    } catch {
      return null;
    }
  }
}
