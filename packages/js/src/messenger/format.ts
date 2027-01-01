import type { ChatMeta } from '../chat/types.ts';
import type { CallItem, HistoryItem } from './types.ts';

export const listTime = (iso: string) => {
  const at = new Date(iso);
  const days = Math.round((new Date().setHours(0, 0, 0, 0) - new Date(iso).setHours(0, 0, 0, 0)) / 86_400_000);
  if (days <= 0) return at.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
  if (days === 1) return 'Yesterday';
  if (days < 7) return at.toLocaleDateString([], { weekday: 'short' });
  return at.toLocaleDateString([], { day: 'numeric', month: 'short' });
};

export const spoken = (seconds: number) => {
  const m = Math.floor(seconds / 60);
  return m ? `${m} min ${seconds % 60} s` : `${seconds} s`;
};

export const timer = (seconds: number) => `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, '0')}`;

export const callLine = (c: CallItem) => {
  const word = c.direction === 'missed' ? 'Missed' : c.direction === 'dialled' ? 'Dialled' : 'Received';
  if (c.seconds !== null) return `${word}, ${spoken(c.seconds)}`;
  if (c.reason === 'no_answer' && c.direction === 'dialled') return `${word}, no answer`;
  if (c.reason === 'declined') return `${word}, declined`;
  if (c.reason === 'cancelled' && c.direction === 'dialled') return `${word}, cancelled`;
  return word;
};

export const historyLine = (h: HistoryItem) => {
  const last = h.lastMessage;
  if (!last) return '';
  const body = last.deleted ? 'Deleted message' : last.kind === 'image' ? (last.preview ? `Photo: ${last.preview}` : 'Photo') : last.kind === 'voice' ? 'Voice note' : last.kind === 'file' ? last.preview || 'Document' : last.preview;
  if (last.author === 'customer') return `You: ${body}`;
  return last.author === 'agent' && h.agentName ? `${h.agentName.split(' ')[0]}: ${body}` : body;
};

export const refusalText = (code: string) => {
  if (code === 'no_agent' || code === 'take_the_chat_first') return 'No one is on your chat yet. Send a message and call once a person joins.';
  if (code === 'minutes_used' || code === 'call_minutes_used') return 'Calls are not available right now. Please send a message.';
  if (code === 'recording_unavailable') return 'Calls cannot be recorded right now, so they are off.';
  if (code === 'calls_off' || code === 'customer_calls_off') return 'Calls are turned off. Please send a message.';
  if (code === 'rate_limited') return 'Too many calls. Please wait a minute.';
  return 'The call could not be connected. Please try again.';
};

/** What the call card in a chat says, from the customer's side. */
export const callCardTitle = (meta: ChatMeta | null | undefined) => {
  if (meta?.callStatus !== 'missed') return 'Voice call';
  if (meta.callReason === 'declined') return 'Call declined';
  if (meta.by !== 'customer') return 'Missed call';
  return meta.callReason === 'cancelled' ? 'Call cancelled' : 'Call not answered';
};

/** Only a call the customer did not get to is marked in the warning colour. */
export const callCardAlert = (meta: ChatMeta | null | undefined) => meta?.callStatus === 'missed' && meta.by !== 'customer' && meta.callReason !== 'declined';
