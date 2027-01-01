export type Tab = 'chats' | 'calls' | 'updates' | 'help';
export type CallFilter = 'all' | 'missed' | 'received' | 'dialled';

export interface Features {
  chats: boolean;
  calls: boolean;
  customerCalls: boolean;
  history: boolean;
  inbox: boolean;
  help: boolean;
  tickets?: boolean;
  reactions?: boolean;
  /** The project's topics, offered before a new chat. */
  topics?: Array<{ id: string; title: string; hint?: string }>;
  mute?: boolean;
  mutedChats?: string[];
  emailCopy?: boolean;
  attachments: boolean;
  voiceNotes: boolean;
  screenShare: boolean;
  assistant: boolean;
  walkthrough: { on: boolean; version: number; done: boolean; step: number; text: Record<string, string> };
  tabs: { order: Tab[]; first: Tab | null };
  replyTime: string | null;
}

export interface Badges {
  chats: number | null;
  missedCalls: number | null;
  inbox: number | null;
}

export interface HistoryItem {
  id: string;
  title: string | null;
  state: string;
  agentName: string | null;
  agentAvatarUrl: string | null;
  agentOnline: boolean | null;
  lastMessage: { author: string; kind: string; preview: string; deleted?: boolean } | null;
  unread: number;
  lastMessageAt: string;
  canReply?: boolean;
  thisDevice?: boolean;
}

export interface CallItem {
  id: string;
  conversationId: string;
  chatTitle: string | null;
  direction: 'missed' | 'dialled' | 'received';
  reason: string | null;
  startedAt: string;
  seconds: number | null;
  agentName: string | null;
}

export interface ActiveCall {
  id: string;
  conversationId: string;
  status: string;
  startedBy: string;
  agentName: string | null;
}

export type TicketStatus = 'open' | 'pending' | 'resolved' | 'closed';

/** A ticket the team raised on one of this person's chats. The timeline comes only with a single ticket. */
export interface TicketItem {
  id: string;
  number: number;
  subject: string;
  status: TicketStatus;
  conversationId: string | null;
  createdAt: string;
  updatedAt: string;
  dueAt?: string;
  timeline?: Array<{ at: string; status: TicketStatus; note?: string }>;
}

export interface HelpArticle {
  id: string;
  title: string;
  topic: string;
  summary: string;
  steps: string[];
  /** Paragraphs shown under the summary. */
  body?: string[];
}

export interface HelpSource {
  /** The whole article, when a search only lists titles and summaries. */
  article?(id: string): Promise<HelpArticle>;
  search(query: string): Promise<HelpArticle[]>;
  helpful?(id: string, yes: boolean): void;
}

export const NO_FEATURES: Features = { chats: true, calls: false, customerCalls: false, history: false, inbox: false, help: false, tickets: false, reactions: false, attachments: true, voiceNotes: true, screenShare: false, assistant: false, walkthrough: { on: false, version: 1, done: false, step: 0, text: {} }, tabs: { order: ['chats'], first: null }, replyTime: null };
