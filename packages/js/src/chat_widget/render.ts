import { CHAT_REACTIONS, type ChatConversation, type ChatMessage } from '../chat/types.ts';
import { markMatches } from '../chat/search.ts';
import { h } from './dom.ts';
import { icons } from './icons.ts';

export const FACES = ['😠', '😕', '😐', '🙂', '😍'];
export const WORDS = ['Very bad', 'Bad', 'Okay', 'Good', 'Loved it'];

/** System lines worded for the customer: "You ended the chat", "Ada joined the chat". */
export const systemText = (m: ChatMessage): string => {
  const meta = m.meta;
  const you = meta?.by === 'customer';
  const who = you ? 'You' : (meta?.name ?? 'The team');
  switch (meta?.event) {
    case 'joined':
      return `${meta.name ?? 'Someone from the team'} joined the chat`;
    case 'ended':
      return meta.by === 'auto' ? 'This chat closed after 24 hours without messages' : `${who} ended the chat`;
    case 'screenshot':
      return `${who} took a screenshot`;
    case 'recording_started':
      return `${who} started recording the screen`;
    case 'recording_stopped':
      return `${who} stopped recording the screen`;
    case 'rated':
      return `You rated this chat ${FACES[(meta.rating ?? 3) - 1]} ${WORDS[(meta.rating ?? 3) - 1]}`;
    default:
      return m.body;
  }
};

export const preview = (m: ChatMessage) =>
  m.deleted ? 'Deleted message' : m.kind === 'image' ? `📷 ${m.body || 'Photo'}` : m.kind === 'voice' ? '🎤 Voice note' : m.kind === 'file' ? `📄 ${m.attachment?.name ?? 'Document'}` : m.body;

const who = (m: ChatMessage) => (m.author === 'customer' ? 'You' : m.author === 'bot' ? 'AI assistant' : (m.authorName ?? 'Team'));
export const safeUrl = (u: string | null | undefined) => (u && /^https:\/\//.test(u) ? u : null);

/** A rep's photo or initial, or a sparkle for the AI assistant, beside the first bubble of a group. */
const rep = (m: ChatMessage, first: boolean) => {
  if (!first) return h('div', { class: 'rep gap' });
  if (m.author === 'bot') return h('div', { class: 'rep', html: icons.sparkle, 'aria-hidden': 'true' });
  const url = safeUrl(m.authorAvatarUrl);
  return h('div', { class: 'rep', 'aria-hidden': 'true' }, url ? h('img', { src: url, alt: '' }) : (m.authorName ?? 'T')[0]!.toUpperCase());
};

const clock = (iso: string) => new Date(iso).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });

const tick = (m: ChatMessage, c: ChatConversation | null) => {
  if (m.failed && !m.pending) return h('span', { class: 'unsent', title: 'Not sent' }, 'Not sent');
  if (m.pending) return h('span', { html: icons.clock, title: m.failed ? 'Waiting for the network' : 'Sending' });
  if (c && m.seq <= c.agentReadSeq) return h('span', { html: icons.ticks.replace('class="tick"', 'class="tick read"'), title: 'Read' });
  return h('span', { html: icons.ticks, title: 'Delivered' });
};

export interface RenderCtx {
  conversation: ChatConversation | null;
  byId: (id: string | null) => ChatMessage | undefined;
  mediaUrl: (key: string) => Promise<string | null>;
  onReply: (m: ChatMessage) => void;
  onJump: (id: string) => void;
  onView: (url: string) => void;
  dataSaver: boolean;
  /** Words being searched for, marked in the bubbles. */
  query?: string;
  upload?: { clientId: string; percent: number } | null;
  /** Given only while the company has reactions on and the chat can still be written in. */
  react?: (messageId: string, emoji: string | null) => void;
}

const picker = (m: ChatMessage, ctx: RenderCtx, mine: string | undefined) => {
  const box = h('div', { class: 'picker', role: 'group', 'aria-label': 'React', hidden: true });
  box.append(
    ...CHAT_REACTIONS.map((emoji) =>
      h('button', { 'aria-pressed': String(emoji === mine), 'aria-label': emoji === mine ? 'Remove your reaction' : `React ${emoji}`, onclick: () => ctx.react!(m.id, emoji === mine ? null : emoji) }, emoji),
    ),
  );
  box.addEventListener('keydown', (e) => {
    if ((e as KeyboardEvent).key === 'Escape') box.hidden = true;
  });
  return box;
};

const reactionChips = (m: ChatMessage, ctx: RenderCtx) =>
  m.deleted || !m.reactions?.length
    ? null
    : h(
        'div',
        { class: 'reactions' },
        ...m.reactions.map((r) =>
          r.by === 'customer' && ctx.react
            ? h('button', { class: 'reaction own', 'aria-label': `Your reaction ${r.emoji}, remove`, onclick: () => ctx.react!(m.id, null) }, r.emoji)
            : h('span', { class: `reaction${r.by === 'customer' ? ' own' : ''}`, 'aria-label': r.by === 'customer' ? 'Your reaction' : 'Reaction from the team' }, r.emoji),
        ),
      );

const quote = (m: ChatMessage, onTap?: () => void) => h('div', { class: 'quote', onclick: onTap }, h('b', {}, who(m)), preview(m));

export const replyPreview = quote;

const image = (m: ChatMessage, ctx: RenderCtx) => {
  const a = m.attachment!;
  const img = h('img', { class: 'img', alt: m.body || 'Photo', width: a.w ?? 240, style: `aspect-ratio:${a.w ?? 4}/${a.h ?? 3};${a.thumb ? `background-image:url(data:image/jpeg;base64,${a.thumb})` : ''}` }) as HTMLImageElement;
  const load = async () => {
    const url = await ctx.mediaUrl(a.key);
    if (url) {
      img.src = url;
      img.onclick = () => ctx.onView(url);
    }
  };
  if (a.key && !ctx.dataSaver) void load();
  else if (a.key) img.onclick = () => void load();
  return img;
};

const voice = (m: ChatMessage, ctx: RenderCtx) => {
  const a = m.attachment!;
  const wave = (a.waveform?.length ? a.waveform : Array(32).fill(20)).map((v) => h('i', { style: `height:${4 + (24 * v) / 100}px` }));
  const audio = new Audio();
  let rate = 1;
  const play = h('button', { class: 'play', 'aria-label': 'Play voice note', html: icons.play });
  const speed = h('button', { class: 'speed', 'aria-label': 'Playback speed' }, '1×');
  audio.ontimeupdate = () => {
    const at = audio.duration ? audio.currentTime / audio.duration : 0;
    wave.forEach((b, i) => b.classList.toggle('on', i / wave.length <= at));
  };
  audio.onended = audio.onpause = () => (play.innerHTML = icons.play);
  audio.onplay = () => (play.innerHTML = icons.pause);
  play.onclick = async () => {
    if (!audio.paused) return audio.pause();
    if (!audio.src) audio.src = (await ctx.mediaUrl(a.key)) ?? '';
    audio.playbackRate = rate;
    await audio.play().catch(() => undefined);
  };
  speed.onclick = () => {
    rate = rate === 1 ? 1.5 : rate === 1.5 ? 2 : 1;
    audio.playbackRate = rate;
    speed.textContent = `${rate}×`;
  };
  const s = Math.round((a.durationMs ?? 0) / 1000);
  return h('div', { class: 'voice' }, play, h('div', { class: 'wave' }, ...wave), speed, h('small', {}, `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`));
};

const file = (m: ChatMessage, ctx: RenderCtx) => {
  const a = h('a', { class: 'file', href: '#', target: '_blank', rel: 'noopener' }, h('span', { html: icons.file }), m.attachment?.name ?? 'Document');
  a.onclick = async (e) => {
    e.preventDefault();
    const url = await ctx.mediaUrl(m.attachment!.key);
    if (url) window.open(url, '_blank', 'noopener');
  };
  return a;
};

export const renderMessage = (m: ChatMessage, first: boolean, ctx: RenderCtx): HTMLElement => {
  if (m.kind === 'system' || m.kind === 'rating') {
    const warn = m.meta?.event === 'screenshot' || m.meta?.event === 'recording_started';
    const photo = m.meta?.event === 'joined' ? safeUrl(m.meta.avatarUrl) : null;
    return h('div', { class: `chip${warn ? ' warn' : ''}`, 'data-id': m.id }, photo ? h('img', { src: photo, alt: '' }) : null, systemText(m));
  }
  const mine = m.author === 'customer';
  const q = ctx.byId(m.replyTo);
  const bubble = h(
    'div',
    { class: 'bubble' },
    first && !mine ? h('div', { class: 'author' }, who(m)) : null,
    q ? quote(q, () => ctx.onJump(q.id)) : null,
    m.deleted ? h('i', {}, 'This message was deleted') : null,
    !m.deleted && m.kind === 'image' && m.attachment ? image(m, ctx) : null,
    !m.deleted && m.kind === 'voice' && m.attachment ? voice(m, ctx) : null,
    !m.deleted && m.kind === 'file' && m.attachment ? file(m, ctx) : null,
    ...(!m.deleted && m.body ? markMatches(m.body, ctx.query ?? '').map((p) => (p.match ? h('mark', {}, p.text) : p.text)) : []),
    h('span', { class: 'meta' }, m.masked ? '🛡 ' : '', clock(m.at), m.pending && ctx.upload && ctx.upload.clientId === m.clientId ? ` Uploading ${ctx.upload.percent}% ` : '', mine ? tick(m, ctx.conversation) : null),
    reactionChips(m, ctx),
  );
  const reply = h('button', { class: 'reply-btn', 'aria-label': 'Reply', html: icons.reply, onclick: () => ctx.onReply(m) });
  const choices = ctx.react && !m.deleted && !m.pending && !m.failed ? picker(m, ctx, m.reactions?.find((r) => r.by === 'customer')?.emoji) : null;
  const open = choices
    ? h('button', { class: 'reply-btn', 'aria-label': 'React', onclick: () => {
        choices.hidden = !choices.hidden;
      } }, '☺')
    : null;
  const row = h('div', { class: `row${mine ? ' mine' : ''}${first ? ' first' : ''}`, 'data-id': m.id }, mine ? choices : rep(m, first), mine ? open : null, mine ? reply : null, bubble, mine ? null : reply, mine ? null : open, mine ? null : choices);
  let startX = 0;
  row.addEventListener('touchstart', (e) => (startX = (e as TouchEvent).touches[0]!.clientX), { passive: true });
  row.addEventListener('touchmove', (e) => {
    const dx = Math.max(0, Math.min(70, (e as TouchEvent).touches[0]!.clientX - startX));
    bubble.style.transform = `translateX(${dx}px)`;
  }, { passive: true });
  row.addEventListener('touchend', () => {
    const swiped = parseFloat(bubble.style.transform.replace(/[^\d.]/g, '') || '0') > 52;
    bubble.style.transition = 'transform .35s var(--spring)';
    bubble.style.transform = '';
    if (swiped) {
      navigator.vibrate?.(8);
      ctx.onReply(m);
    }
  });
  return row;
};
