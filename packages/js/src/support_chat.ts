/** One line in a support chat. `author` is customer, bot (the AI agent), agent (a person) or system. */
export interface SupportChatMessage {
  id: string;
  author: 'customer' | 'bot' | 'agent' | 'system';
  body: string;
  at: string;
}

/** The customer's chat with the app's team. `status` is none before the first message. */
/** A ringing or active voice call on the chat. */
export interface SupportCallInfo {
  id: string;
  status: 'ringing' | 'active';
  startedBy: 'customer' | 'agent';
}

export interface SupportChat {
  id: string | null;
  status: 'none' | 'bot' | 'queued' | 'assigned' | 'resolved';
  messages: SupportChatMessage[];
  /** Set while a call rings or runs; an agent's ringing call is answered with answerSupportCall(call.id). */
  call?: SupportCallInfo | null;
}

export type Handoff = 'connecting' | 'team_unavailable' | 'failed';

const AUTHORS = new Set(['customer', 'bot', 'agent', 'system']);
const STATUSES = new Set(['bot', 'queued', 'assigned', 'resolved']);

const messagesOf = (raw: unknown): SupportChatMessage[] => {
  const out: SupportChatMessage[] = [];
  for (const m of Array.isArray(raw) ? raw : []) {
    const r = (m ?? {}) as Record<string, unknown>;
    if (typeof r.id !== 'string' || typeof r.body !== 'string' || typeof r.at !== 'string' || !AUTHORS.has(String(r.author))) continue;
    out.push({ id: r.id, author: r.author as SupportChatMessage['author'], body: r.body, at: r.at });
  }
  return out;
};

const statusOf = (v: unknown): SupportChat['status'] => (STATUSES.has(String(v)) ? (v as SupportChat['status']) : 'none');

/** Reads GET or POST /v1/support/chat, adding new lines after the ones already shown. */
export const parseSupportChat = (json: unknown, before: SupportChatMessage[] = []): SupportChat => {
  const r = (json ?? {}) as { conversation?: { id?: unknown; status?: unknown } | null; messages?: unknown };
  const seen = new Set(before.map((m) => m.id));
  return {
    id: typeof r.conversation?.id === 'string' ? r.conversation.id : null,
    status: statusOf(r.conversation?.status),
    messages: [...before, ...messagesOf(r.messages).filter((m) => !seen.has(m.id))],
  };
};

const MY_CHAT = 'subscription { myChat { id status messages { id author body at } call { id status startedBy } } }';

type Socket = { send(data: string): void; close(): void; onopen: (() => void) | null; onmessage: ((e: { data: unknown }) => void) | null; onclose: (() => void) | null };

/**
 * Opens the live socket for this device's chat and calls `onChange` with each pushed state, until the returned stop
 * function is called. Open it while the chat screen is visible; nothing polls.
 */
export const watchSupportChat = (
  url: string,
  publicKey: string,
  installId: string,
  onChange: (chat: SupportChat | null) => void,
  open: (url: string) => Socket = (u) => new (globalThis as unknown as { WebSocket: new (u: string, p: string) => Socket }).WebSocket(u, 'graphql-transport-ws'),
  retryBaseMs = 1000,
  deviceSecret?: string,
): (() => void) => {
  let stopped = false;
  let failures = 0;
  let current: Socket | null = null;
  let timer: ReturnType<typeof setTimeout> | undefined;
  const connect = () => {
    if (stopped) return;
    const ws = (current = open(url));
    ws.onopen = () => ws.send(JSON.stringify({ type: 'connection_init', payload: { authorization: `Bearer ${publicKey}`, installId, ...(deviceSecret ? { deviceSecret } : {}) } }));
    ws.onclose = () => {
      if (stopped || current !== ws) return;
      failures += 1;
      timer = setTimeout(connect, retryBaseMs * 2 ** Math.min(failures - 1, 5));
    };
    ws.onmessage = (e) => {
      const m = JSON.parse(String(e.data)) as { type: string; payload?: { data?: { myChat?: unknown } } };
      if (m.type === 'connection_ack') ws.send(JSON.stringify({ id: '1', type: 'subscribe', payload: { query: MY_CHAT } }));
      else if (m.type === 'ping') ws.send(JSON.stringify({ type: 'pong' }));
      else if (m.type === 'next') {
        failures = 0;
        const c = m.payload?.data?.myChat as Record<string, unknown> | null | undefined;
        const call = c?.call as SupportCallInfo | null | undefined;
        onChange(c ? { id: typeof c.id === 'string' ? c.id : null, status: statusOf(c.status), messages: messagesOf(c.messages), call: call && typeof call.id === 'string' ? call : null } : null);
      }
    };
  };
  connect();
  return () => {
    stopped = true;
    if (timer) clearTimeout(timer);
    current?.close();
  };
};
