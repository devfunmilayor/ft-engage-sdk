/** A picture, voice note or document (PDF, Word, Excel, PowerPoint, CSV or text) in a chat. `key` is empty while it is still uploading. */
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
  event: 'joined' | 'ended' | 'reopened' | 'screenshot' | 'recording_started' | 'recording_stopped' | 'rated' | 'screen_share' | 'notice' | 'call';
  by?: 'customer' | 'agent' | 'auto';
  name?: string | null;
  /** The rep's photo, on "joined" lines. */
  avatarUrl?: string | null;
  rating?: number;
  seconds?: number;
  callId?: string | null;
  callStatus?: string | null;
  /** Why a call ended: `completed`, `no_answer`, `declined` or `cancelled`. */
  callReason?: string | null;
}

/** The reactions a message can take. The server refuses any other. */
export const CHAT_REACTIONS = ['👍', '❤️', '😂', '😮', '😢', '🙏'] as const;

/** One side's reaction to a message. */
export interface ChatReaction {
  emoji: string;
  by: 'customer' | 'agent';
}

export interface ChatMessage {
  id: string;
  seq: number;
  kind: 'text' | 'image' | 'voice' | 'file' | 'system' | 'rating';
  author: 'customer' | 'bot' | 'agent' | 'system';
  /** First name of the person from the team who wrote it. */
  authorName: string | null;
  /** The rep's photo, when they have one. */
  authorAvatarUrl?: string | null;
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
  /** Absent while the company has reactions off. */
  reactions?: ChatReaction[];
}

export interface ChatConversation {
  id: string;
  state: 'bot' | 'queued' | 'agent' | 'ended';
  agentName: string | null;
  /** The rep's photo, when they have one. */
  agentAvatarUrl?: string | null;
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

/** Every colour a chat screen draws in one mode, from the server, already checked for readable contrast. */
export interface ChatPalette {
  background: string;
  header: string;
  onHeader: string;
  accent: string;
  onAccent: string;
  mine: string;
  onMine: string;
  theirs: string;
  onTheirs: string;
  muted: string;
  tick: string;
  link: string;
}

export interface ChatTheme {
  accent: string | null;
  teamName: string | null;
  avatarUrl: string | null;
  greeting: string;
  /** The preset palette chosen in the console, or null for one made from the accent. */
  palette?: string | null;
  /** The server's colours for light and dark mode; missing from older servers. */
  colors?: { light: ChatPalette; dark: ChatPalette } | null;
}

/**
 * Everything a chat screen draws. `status` is loading at first, ready once the session is open, paused when the
 * company's trial has ended unpaid, off when chat is not turned on, and offline while the network is down (the
 * screen still shows the cached chat, and messages queue).
 */
/** A notice about how the customer writes: a warning for foul language, or the strict warning once it keeps happening. */
export interface ChatConduct {
  level: 'warning' | 'strict';
  strikes: number;
  text: string;
}

export type ChatPut = (url: string, headers: Record<string, string>, body: Uint8Array | Blob, onSent: (fraction: number) => void) => Promise<number>;

export interface ChatSnapshot {
  /** How far the picture, voice note or file being sent has got. */
  upload?: { clientId: string; percent: number } | null;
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
  /** The area the team marked on the shared screen, as fractions of its size. */
  highlight?: { x: number; y: number; w: number; h: number } | null;
  /** The latest picture of the team member's own screen, as a data URL. */
  agentFrame?: string | null;
  /** The customer's chat notification switch: when off, replies do not push to this device. */
  notify?: boolean;
  /** Set when the last message used foul language; show it to the customer, then clear it with `dismissConduct`. */
  conduct?: ChatConduct | null;
}

export interface ChatUser {
  id: string;
  /** HMAC from your server (identity verification), so the chat is tied to this signed-in person. */
  hash: string;
  expiresAt?: number;
}

export type Fetch = (url: string, init?: { method?: string; headers?: Record<string, string>; body?: unknown }) => Promise<{ status: number; ok?: boolean; json?: () => Promise<unknown>; text?: () => Promise<string> }>;
