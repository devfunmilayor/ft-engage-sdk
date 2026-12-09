/** A picture, voice note or PDF in a chat. `key` is empty while it is still uploading. */
export interface ChatAttachment {
  key: string;
  mime: string;
  size: number;
  w?: number;
  h?: number;
  durationMs?: number;
  waveform?: number[];
  thumb?: string;
  name?: string;
}

/** What a system line is about, so each side words it for itself. */
export interface ChatMeta {
  event: 'joined' | 'ended' | 'reopened' | 'screenshot' | 'recording_started' | 'recording_stopped' | 'rated' | 'screen_share' | 'notice';
  by?: 'customer' | 'agent' | 'auto';
  name?: string | null;
  rating?: number;
  seconds?: number;
}

export interface ChatMessage {
  id: string;
  seq: number;
  kind: 'text' | 'image' | 'voice' | 'file' | 'system' | 'rating';
  author: 'customer' | 'bot' | 'agent' | 'system';
  /** First name of the person from the team who wrote it. */
  authorName: string | null;
  body: string;
  replyTo: string | null;
  attachment: ChatAttachment | null;
  masked: boolean;
  deleted: boolean;
  meta: ChatMeta | null;
  clientId: string | null;
  at: string;
  /** Not on the server yet: queued while offline, or uploading. */
  pending?: boolean;
  /** The last try failed; it is retried automatically. */
  failed?: boolean;
}

export interface ChatConversation {
  id: string;
  state: 'bot' | 'queued' | 'agent' | 'ended';
  agentName: string | null;
  lastSeq: number;
  customerReadSeq: number;
  agentReadSeq: number;
  customerDeliveredSeq: number;
  endedBy: 'customer' | 'agent' | 'auto' | null;
  endedAt: string | null;
  rating: number | null;
  createdAt: string;
  call: { id: string; status: string; startedBy: string } | null;
}

export interface ChatTheme {
  accent: string | null;
  teamName: string | null;
  avatarUrl: string | null;
  greeting: string;
}

/**
 * Everything a chat screen draws. `status` is loading at first, ready once the session is open, paused when the
 * company's trial has ended unpaid, off when chat is not turned on, and offline while the network is down (the
 * screen still shows the cached chat, and messages queue).
 */
export interface ChatSnapshot {
  status: 'loading' | 'ready' | 'paused' | 'off' | 'offline' | 'error';
  theme: ChatTheme;
  options: { dataSaver: boolean; blockScreenshots: boolean };
  conversation: ChatConversation | null;
  messages: ChatMessage[];
  /** Earlier chats, newest first; they are ended and read-only. */
  earlier: ChatConversation[];
  agentTyping: string | null;
  hasOlder: boolean;
  error: string | null;
  /** Screen sharing: `asked` (the team asked to see this app's screen) or `on` (sharing). */
  screen?: 'asked' | 'on' | null;
  /** Who asked to see the screen. */
  screenAskedBy?: string | null;
  /** Where the team last pointed on the shared screen, as fractions of its width and height. */
  point?: { x: number; y: number; at: number } | null;
}

export interface ChatUser {
  id: string;
  /** HMAC from your server (identity verification), so the chat is tied to this signed-in person. */
  hash: string;
  expiresAt?: number;
}

export type Fetch = (url: string, init?: { method?: string; headers?: Record<string, string>; body?: unknown }) => Promise<{ status: number; ok?: boolean; json?: () => Promise<unknown>; text?: () => Promise<string> }>;
