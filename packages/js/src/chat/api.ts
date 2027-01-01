import { DEVICE_SECRET_HEADER } from '../device_secret.ts';
import type { ChatConduct, ChatConversation, ChatMessage, ChatPut, ChatTheme, ChatUser, Fetch } from './types.ts';

export class ChatPaused extends Error {
  readonly state: string;
  constructor(state: string) {
    super('chat_paused');
    this.state = state;
  }
}

export class ChatProblem extends Error {
  readonly status: number;
  constructor(status: number, code: string) {
    super(code);
    this.status = status;
  }
}

const WORKS_PAUSED = ['/v1/chat/state', '/v1/chat/inbox', '/v1/chat/tour', '/v1/chat/help'];

export interface SessionInfo {
  token: string;
  expiresAt: number;
  state: string;
  theme: ChatTheme;
  options: { dataSaver: boolean; blockScreenshots: boolean };
  conversations: ChatConversation[];
}

/** Talks to /v1/chat with an hour-long session from the chat key, renewed before it runs out. */
export class ChatApi {
  private session: SessionInfo | null = null;
  private opening: Promise<SessionInfo> | null = null;
  private readonly base: string;
  private readonly chatKey: string;
  private readonly installId: string;
  deviceSecret: string | undefined;
  private readonly user: ChatUser | undefined;
  private readonly doFetch: Fetch;
  private readonly now: () => number;
  /** The customer's chat notification switch, sent with each session. */
  notify = true;
  put: ChatPut | undefined;
  messenger = false;
  private askedAsMessenger = false;
  private askingAsMessenger = false;

  constructor(endpoint: string, chatKey: string, installId: string, user: ChatUser | undefined, doFetch: Fetch, now: () => number = Date.now) {
    this.base = endpoint.replace(/\/+$/, '');
    this.chatKey = chatKey;
    this.installId = installId;
    this.user = user;
    this.doFetch = doFetch;
    this.now = now;
  }

  get paused(): boolean {
    return this.session?.state === 'paused';
  }

  get raw(): Record<string, unknown> {
    return (this.session ?? {}) as unknown as Record<string, unknown>;
  }

  get token(): string {
    return this.session?.token ?? '';
  }

  private async json(res: { status: number; json?: () => Promise<unknown>; text?: () => Promise<string> }): Promise<Record<string, unknown>> {
    if (res.json) return ((await res.json().catch(() => ({}))) ?? {}) as Record<string, unknown>;
    const text = res.text ? await res.text() : '';
    try {
      return JSON.parse(text) as Record<string, unknown>;
    } catch {
      return {};
    }
  }

  /** Opens (or renews) the session; ChatPaused when the trial ended unpaid or chat is off. */
  async open(force = false): Promise<SessionInfo> {
    if (!force && this.session && this.askedAsMessenger === this.messenger && this.session.expiresAt - this.now() > 5 * 60_000) return this.session;
    if (this.opening && this.askingAsMessenger !== this.messenger) return this.opening.catch(() => undefined).then(() => this.open(force));
    const asMessenger = (this.askingAsMessenger = this.opening ? this.askingAsMessenger : this.messenger);
    this.opening ??= (async () => {
      try {
        const res = await this.doFetch(`${this.base}/v1/chat/session`, {
          method: 'POST',
          headers: { authorization: `Bearer ${this.chatKey}`, 'content-type': 'application/json', ...(this.deviceSecret ? { [DEVICE_SECRET_HEADER]: this.deviceSecret } : {}) },
          body: JSON.stringify({ installId: this.installId, notify: this.notify, ...(asMessenger ? { client: { messenger: 1 } } : {}), ...(this.user ? { userId: this.user.id, userHash: this.user.hash, userHashExpiresAt: this.user.expiresAt } : {}) }),
        });
        const body = await this.json(res);
        if (res.status === 402) throw new ChatPaused(String(body.state ?? 'paused'));
        if (res.status === 403 && body.error === 'chat_not_enabled') throw new ChatPaused('off');
        if (res.status !== 200) throw new ChatProblem(res.status, String(body.error ?? 'session_failed'));
        this.askedAsMessenger = asMessenger;
        this.session = { ...(body as unknown as SessionInfo), expiresAt: Date.parse(String(body.expiresAt)) };
        return this.session;
      } finally {
        this.opening = null;
      }
    })();
    return this.opening;
  }

  async call(method: string, path: string, body?: unknown, retried = false): Promise<Record<string, unknown>> {
    const session = await this.open();
    if (session.state === 'paused' && !WORKS_PAUSED.some((p) => path.startsWith(p))) throw new ChatPaused('paused');
    const res = await this.doFetch(`${this.base}${path}`, {
      method,
      headers: { authorization: `Bearer ${this.token}`, ...(body !== undefined ? { 'content-type': 'application/json' } : {}) },
      ...(body !== undefined ? { body: JSON.stringify(body) } : {}),
    });
    const out = await this.json(res);
    if (res.status === 401 && !retried) {
      await this.open(true);
      return this.call(method, path, body, true);
    }
    if (res.status === 402) throw new ChatPaused('paused');
    if (res.status >= 300) throw new ChatProblem(res.status, String(out.error ?? 'failed'));
    return out;
  }

  messages(conversationId: string | null, range: { since?: number; before?: number }) {
    const q = new URLSearchParams();
    if (conversationId) q.set('conversationId', conversationId);
    if (range.since !== undefined) q.set('since', String(range.since));
    if (range.before !== undefined) q.set('before', String(range.before));
    return this.call('GET', `/v1/chat/messages?${q}`) as Promise<{ conversation: ChatConversation | null; messages: ChatMessage[]; more?: boolean }>;
  }

  send(message: Record<string, unknown>) {
    return this.call('POST', '/v1/chat/messages', message) as Promise<{ conversation: ChatConversation; messages: ChatMessage[]; conduct?: ChatConduct }>;
  }

  /** Uploads straight to storage with a short-lived link; our servers never see the bytes. */
  async upload(conversationId: string | null, kind: string, type: string, bytes: Uint8Array | Blob, onSent?: (fraction: number) => void): Promise<{ conversationId: string; key: string }> {
    const size = bytes instanceof Uint8Array ? bytes.byteLength : (bytes as Blob).size;
    const link = (await this.call('POST', '/v1/chat/uploads', { ...(conversationId ? { conversationId } : {}), kind, type, size })) as { conversationId: string; key: string; url: string };
    const headers = { 'content-type': type };
    const status = onSent && this.put ? await this.put(link.url, headers, bytes, onSent) : (await this.doFetch(link.url, { method: 'PUT', headers, body: bytes })).status;
    if (status >= 300) throw new ChatProblem(status, 'upload_failed');
    return { conversationId: link.conversationId, key: link.key };
  }

  async mediaUrl(key: string): Promise<string> {
    return String((await this.call('GET', `/v1/chat/media?key=${encodeURIComponent(key)}`)).url);
  }
}
