import { createElement as h, useEffect, useRef, useState } from 'react';
import { FlatList, Image, KeyboardAvoidingView, Linking, Platform, Pressable, Text, TextInput, View } from 'react-native';
import { CHAT_REACTIONS, callCardAlert, callCardTitle, markMatches, searchMessages, spoken } from '@ft-engage/sdk';
import type { ChatAttachment, ChatMessage, ChatSnapshot, FtEngageChat } from '@ft-engage/sdk';
import { Menu } from './menu.ts';
import { avatar, backHeader, box, button, tap, txt } from './parts.ts';
import type { Colors, Node } from './parts.ts';

/** A file the app's own picker or recorder made; React Native has none built in. */
export interface Picked {
  kind: 'image' | 'voice' | 'file';
  bytes: Uint8Array | Blob;
  type: string;
  extra?: Partial<ChatAttachment>;
}

export type Pickers = Partial<Record<'attach' | 'camera' | 'voice', () => Promise<Picked | null>>>;

const clock = (at: string) => new Date(at).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
const day = (at: string) => new Date(at).toLocaleDateString([], { day: 'numeric', month: 'short', year: 'numeric' });
const HOUR = 3600_000;
const FACES = ['😠', '😕', '😐', '🙂', '😍'];
const WORDS = ['Very bad', 'Bad', 'Okay', 'Good', 'Loved it'];

export const systemLine = (m: ChatMessage): string => {
  const meta = m.meta;
  const who = meta?.by === 'customer' ? 'You' : (meta?.name ?? 'The team');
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
    default:
      return m.body;
  }
};

const Media = ({ c, chat, m }: { c: Colors; chat: FtEngageChat; m: ChatMessage }) => {
  const a = m.attachment!;
  const [url, setUrl] = useState<string | null>(null);
  useEffect(() => {
    if (a.key) void chat.mediaUrl(a.key).then(setUrl);
  }, [a.key]);
  if (m.kind === 'image') {
    const source = url ?? (a.thumb ? `data:image/jpeg;base64,${a.thumb}` : null);
    return source ? h(Image, { accessibilityLabel: 'Photo', source: { uri: source }, style: { width: 220, height: a.w && a.h ? Math.min(300, (220 * a.h) / a.w) : 160, borderRadius: 10 } }) : txt('Photo', { color: c.muted });
  }
  const label = m.kind === 'voice' ? `Voice note, ${spoken(Math.round((a.durationMs ?? 0) / 1000))}` : (a.name ?? 'Document');
  return tap(label, () => url && void Linking.openURL(url), { flexDirection: 'row', gap: 8, alignItems: 'center', minHeight: 40 }, txt(m.kind === 'voice' ? '▶' : '▤', { color: c.accentText, fontSize: 18 }), txt(label, { color: c.ink }));
};

export interface ThreadProps {
  c: Colors;
  chat: FtEngageChat;
  snap: ChatSnapshot;
  team: string | null | undefined;
  back: () => void;
  call: (() => void) | null;
  attachments: boolean;
  voiceNotes: boolean;
  pickers: Pickers;
  pinned: boolean;
  togglePin: () => void;
  mark: (name: string) => (node: unknown) => void;
  /** Your clipboard; Copy shows only when given. */
  copy?: ((text: string) => void) | undefined;
  /** Set by the thread so the phone's back button closes its menu or search first. */
  intercept?: { current: (() => boolean) | null };
  /** Space above the screen, so the keyboard does not cover the composer. */
  offset?: number;
  /** True while the company has reactions on. */
  reactions?: boolean;
  /** Null when one chat cannot be muted on its own. */
  muted?: boolean | null;
  toggleMute?: () => void;
  /** Present when the signed in person can have this chat emailed to them. */
  email?: (() => void) | null;
}

export const Thread = ({ c, chat, snap, team, back, call, attachments, voiceNotes, pickers, pinned, togglePin, mark, copy, intercept, offset, reactions, muted, toggleMute, email }: ThreadProps) => {
  const [text, setText] = useState('');
  const [reply, setReply] = useState<ChatMessage | null>(null);
  const [menu, setMenu] = useState(false);
  const [chosen, setChosen] = useState<ChatMessage | null>(null);
  const [query, setQuery] = useState<string | null>(null);
  const searching = !!query?.trim();
  const shown = searchMessages(snap.messages, query ?? '');
  const conv = snap.conversation;
  const ended = conv?.state === 'ended';
  const rep = conv?.state === 'agent' ? (conv.agentName ?? team ?? 'Support') : (team ?? 'Support');
  useEffect(() => chat.seen(), [snap.messages.length]);
  if (intercept) {
    intercept.current = () => {
      if (menu) setMenu(false);
      else if (chosen) setChosen(null);
      else if (query !== null) setQuery(null);
      else return false;
      return true;
    };
  }
  useEffect(
    () => () => {
      if (intercept) intercept.current = null;
    },
    [],
  );
  const status = snap.agentTyping ? `${snap.agentTyping} is typing…` : conv?.state === 'agent' ? 'Online' : conv?.state === 'queued' ? 'Connecting you to a person' : ended ? 'Chat ended' : conv?.state === 'bot' ? 'AI assistant' : 'We usually reply in a few minutes';
  const send = () => {
    if (!text.trim()) return;
    chat.send(text, { replyTo: reply?.id ?? null });
    setText('');
    setReply(null);
  };
  const pick = async (from: () => Promise<Picked | null>) => {
    const got = await from().catch(() => null);
    if (got) chat.sendMedia(got.kind, got.bytes, got.type, got.extra ?? {}, '', reply?.id ?? null);
    setReply(null);
  };
  const icon = (label: string, glyph: string, run: () => void) => tap(label, run, { width: 44, height: 44, alignItems: 'center', justifyContent: 'center' }, txt(glyph, { color: c.muted, fontSize: 20 }));
  const callCard = (m: ChatMessage) => {
    const missed = m.meta?.callStatus === 'missed';
    const title = callCardTitle(m.meta);
    return h(
      View,
      { key: m.id, style: { alignSelf: 'flex-start', flexDirection: 'row', alignItems: 'center', gap: 12, padding: 12, marginTop: 8, borderRadius: 14, borderWidth: 1, borderColor: c.line, backgroundColor: c.bg } },
      txt('✆', { color: callCardAlert(m.meta) ? c.red : c.accentText, fontSize: 22 }),
      box({}, txt(title, { color: c.ink, fontWeight: '600' }), txt(!missed && m.meta?.seconds != null ? `${spoken(m.meta.seconds)}, recorded` : clock(m.at), { color: c.muted, fontSize: 12.5 })),
      call ? tap(ended ? 'Request a call back' : 'Call back', call, { minHeight: 40, justifyContent: 'center' }, txt(ended ? 'Request a call back' : 'Call back', { color: c.accentText, fontWeight: '600' })) : null,
    );
  };
  const canReply = (m: ChatMessage) => !ended && !m.deleted && !m.pending && !m.failed;
  const canDelete = (m: ChatMessage) => m.author === 'customer' && !ended && !m.deleted && !m.pending && !m.failed && Date.now() - Date.parse(m.at) < HOUR;
  const actions = (m: ChatMessage): Array<readonly [string, () => void]> => [
    ...(canReply(m) ? [['Reply', () => setReply(m)] as const] : []),
    ...(copy && !m.deleted && m.body ? [['Copy', () => copy(m.body)] as const] : []),
    ...(canDelete(m) ? [['Delete for everyone', () => void chat.remove(m.id)] as const] : []),
  ];
  const canReact = (m: ChatMessage) => !!reactions && canReply(m);
  const mineOn = (m: ChatMessage) => m.reactions?.find((r) => r.by === 'customer')?.emoji;
  const react = (m: ChatMessage, emoji: string | null) => void chat.react(m.id, emoji);
  const picker = (m: ChatMessage) =>
    box(
      { flexDirection: 'row', justifyContent: 'space-around', paddingHorizontal: 8, paddingVertical: 4, borderBottomWidth: 1, borderBottomColor: c.line },
      ...CHAT_REACTIONS.map((emoji) => {
        const on = mineOn(m) === emoji;
        return h(
          View,
          { key: emoji },
          tap(on ? 'Remove your reaction' : `React ${emoji}`, () => {
            setChosen(null);
            react(m, on ? null : emoji);
          }, { width: 48, height: 48, borderRadius: 24, alignItems: 'center', justifyContent: 'center', backgroundColor: on ? c.soft : 'transparent' }, txt(emoji, { fontSize: 24 })),
        );
      }),
    );
  const marks = (m: ChatMessage, mine: boolean) =>
    m.deleted || !m.reactions?.length
      ? null
      : box(
          { flexDirection: 'row', gap: 4, marginTop: 2, justifyContent: mine ? 'flex-end' : 'flex-start' },
          ...m.reactions.map((r) => {
            const own = r.by === 'customer';
            const look = { minWidth: 34, minHeight: 28, borderRadius: 14, paddingHorizontal: 6, alignItems: 'center', justifyContent: 'center', borderWidth: 1, borderColor: own ? c.accent : c.line, backgroundColor: c.bg };
            const face = txt(r.emoji, { fontSize: 15 });
            return own && canReact(m)
              ? h(View, { key: r.by }, tap(`Your reaction ${r.emoji}, remove`, () => react(m, null), look, face))
              : h(View, { key: r.by, accessible: true, accessibilityLabel: `${own ? 'Your reaction' : 'Reaction from the team'} ${r.emoji}`, style: look }, face);
          }),
        );
  const state = (m: ChatMessage, read: boolean) => {
    if (m.pending) {
      if (m.failed) return 'Waiting for the network';
      return snap.upload?.clientId === m.clientId ? `Uploading ${snap.upload?.percent}%` : 'Sending';
    }
    if (m.failed) return 'Not sent';
    return read ? 'Read' : 'Delivered';
  };
  const bubble = (m: ChatMessage): Node => {
    if (m.kind === 'system' || m.kind === 'rating') {
      if ((m.meta as { event?: string } | null | undefined)?.event === 'call') return callCard(m);
      return h(View, { style: { alignItems: 'center', paddingVertical: 6 } }, txt(systemLine(m), { color: c.muted, fontSize: 12, textAlign: 'center' }));
    }
    const mine = m.author === 'customer';
    const prev = shown[shown.indexOf(m) - 1];
    const first = !prev || prev.author !== m.author || prev.kind === 'system' || prev.kind === 'rating' || Date.parse(m.at) - Date.parse(prev.at) > 180_000;
    const quoted = m.replyTo ? snap.messages.find((x) => x.id === m.replyTo) : null;
    const read = !!conv && m.seq <= conv.agentReadSeq;
    const options = actions(m);
    const spoke = canReact(m) ? [...options, ['React', () => setChosen(m)] as const] : options;
    const body = h(
      Pressable,
      {
        onLongPress: options.length ? () => setChosen(m) : undefined,
        accessibilityHint: options.length ? 'Long press for options' : undefined,
        accessibilityActions: spoke.map(([name]) => ({ name, label: name })),
        onAccessibilityAction: (e: { nativeEvent: { actionName: string } }) => spoke.find(([name]) => name === e.nativeEvent.actionName)?.[1](),
      },
      first && !mine ? txt(m.authorName ?? (m.author === 'bot' ? 'Assistant' : (team ?? 'Support')), { color: c.accentText, fontSize: 12.5, fontWeight: '700', marginBottom: 2 }) : null,
      box(
        { padding: 10, borderRadius: 14, backgroundColor: mine ? c.soft : c.bg, borderWidth: mine ? 0 : 1, borderColor: c.line, gap: 4 },
        quoted ? txt(quoted.body || 'Attachment', { color: c.muted, fontSize: 13, borderLeftWidth: 3, borderLeftColor: c.accent, paddingLeft: 8 }, { numberOfLines: 2 }) : null,
        m.deleted ? txt('Deleted message', { color: c.muted, fontStyle: 'italic' }) : m.attachment ? h(Media, { c, chat, m }) : null,
        !m.deleted && m.body
          ? txt(
              markMatches(m.body, query ?? '').map((p, i) => (p.match ? h(Text, { key: i, style: { backgroundColor: c.soft, fontWeight: '700' } }, p.text) : p.text)),
              { color: c.ink, fontSize: 16 },
            )
          : null,
      ),
      txt(`${clock(m.at)}${mine ? ` · ${state(m, read)}` : ''}`, { color: mine && !m.pending && m.failed ? c.red : c.muted, fontSize: 11.5, textAlign: mine ? 'right' : 'left', marginTop: 2 }),
    );
    return h(View, { style: { alignSelf: mine ? 'flex-end' : 'flex-start', maxWidth: '82%', marginTop: first ? 8 : 2 } }, body, marks(m, mine));
  };
  const row = ({ item }: { item: ChatMessage }) => {
    const prev = shown[shown.indexOf(item) - 1];
    return h(View, null, !prev || day(prev.at) !== day(item.at) ? txt(day(item.at), { color: c.muted, fontSize: 12, textAlign: 'center', paddingVertical: 8 }) : null, bubble(item));
  };
  return h(
    KeyboardAvoidingView,
    { behavior: Platform.OS === 'ios' ? 'padding' : undefined, keyboardVerticalOffset: offset ?? 0, style: { flex: 1 } },
    backHeader(
      c,
      rep,
      back,
      avatar(c, rep, conv?.state === 'agent' ? conv.agentAvatarUrl : null, 34),
      call ? h(View, { ref: mark('callButton'), collapsable: false }, icon('Call', '✆', call)) : null,
      icon('More', '⋯', () => setMenu(true)),
    ),
    query === null
      ? null
      : box(
          { flexDirection: 'row', alignItems: 'center', gap: 8, paddingHorizontal: 12, paddingBottom: 6 },
          h(TextInput, {
            value: query,
            autoFocus: true,
            accessibilityLabel: 'Search in this chat',
            placeholder: 'Search in this chat',
            placeholderTextColor: c.muted,
            onChangeText: setQuery,
            style: { flex: 1, minHeight: 44, borderRadius: 10, backgroundColor: c.alt, color: c.ink, paddingHorizontal: 12, fontSize: 16 },
          }),
          searching ? txt(`${shown.length} ${shown.length === 1 ? 'match' : 'matches'}`, { color: c.muted, fontSize: 12.5 }, { accessibilityLiveRegion: 'polite' }) : null,
          icon('Close search', '✕', () => setQuery(null)),
        ),
    txt(status, { color: c.muted, fontSize: 12.5, textAlign: 'center', paddingBottom: 4 }),
    // Upside down, so the newest message stays in view and only what is on screen is drawn.
    h(FlatList, {
      inverted: true,
      data: [...shown].reverse(),
      keyExtractor: (m: ChatMessage) => (m.clientId && m.pending ? `c:${m.clientId}` : m.id),
      renderItem: row,
      extraData: `${query}|${reactions}|${snap.upload?.percent}|${conv?.agentReadSeq}|${conv?.state}`,
      keyboardShouldPersistTaps: 'handled',
      style: { flex: 1, backgroundColor: c.alt },
      contentContainerStyle: { padding: 12 },
      ListHeaderComponent: !searching && conv?.state === 'bot' ? button(c, 'Talk to a person', () => void chat.talkToPerson(), true, { alignSelf: 'flex-start', marginTop: 8 }) : null,
      ListFooterComponent: box(
        {},
        snap.hasOlder ? button(c, searching ? 'Search earlier messages' : 'Earlier messages', () => void chat.loadOlder(), true) : null,
        !searching && snap.messages.length === 0 ? txt(snap.theme.greeting, { color: c.ink, fontSize: 17, fontWeight: '600', textAlign: 'center', padding: 40 }) : null,
        searching && !shown.length ? txt('No message has that word.', { color: c.muted, textAlign: 'center', padding: 24 }) : null,
      ),
    }),
    snap.conduct ? tap('Dismiss the warning', () => chat.dismissConduct(), { padding: 12, backgroundColor: c.soft }, txt(snap.conduct.text, { color: c.ink, fontSize: 13 })) : null,
    snap.status === 'paused' || snap.status === 'off'
      ? txt('Chat is unavailable right now. Please try again later.', { color: c.muted, textAlign: 'center', padding: 18 })
      : ended
        ? box(
            { padding: 14, gap: 10, alignItems: 'center' },
            conv && conv.rating == null ? box({ flexDirection: 'row', gap: 8 }, ...FACES.map((face, i) => h(View, { key: face }, tap(WORDS[i]!, () => void chat.rate(i + 1), { width: 44, height: 44, alignItems: 'center', justifyContent: 'center' }, txt(face, { fontSize: 26 }))))) : null,
            txt('This chat has ended.', { color: c.muted }),
            button(c, 'Start a new chat', () => chat.startNewChat()),
          )
        : h(
            View,
            // The messenger's composer: one rounded field, text on top and actions below.
            { ref: mark('composer'), collapsable: false, style: { margin: 8, padding: 6, borderRadius: 22, borderWidth: 1, borderColor: c.line, backgroundColor: c.bg } },
            reply ? tap('Cancel reply', () => setReply(null), { padding: 8 }, txt(`Replying to: ${reply.body || 'attachment'}  ✕`, { color: c.muted, fontSize: 13 }, { numberOfLines: 1 })) : null,
            h(TextInput, {
              value: text,
              multiline: true,
              maxLength: 4000,
              placeholder: 'Message',
              placeholderTextColor: c.muted,
              accessibilityLabel: 'Message',
              onChangeText: (v: string) => {
                setText(v);
                chat.typing();
              },
              style: { fontSize: 16, color: c.ink, maxHeight: 140, paddingHorizontal: 10, paddingVertical: 8 },
            }),
            box(
              { flexDirection: 'row', alignItems: 'center' },
              attachments && pickers.attach ? icon('Attach a file', '⊕', () => void pick(pickers.attach!)) : null,
              attachments && pickers.camera ? icon('Camera', '◉', () => void pick(pickers.camera!)) : null,
              box({ flex: 1 }),
              voiceNotes && pickers.voice ? icon('Record a voice note', '●', () => void pick(pickers.voice!)) : null,
              h(Pressable, { accessibilityRole: 'button', accessibilityLabel: 'Send', accessibilityState: { disabled: !text.trim() }, disabled: !text.trim(), onPress: send, style: { width: 46, height: 46, borderRadius: 23, backgroundColor: c.accent, alignItems: 'center', justifyContent: 'center', opacity: text.trim() ? 1 : 0.5 } }, txt('➤', { color: c.onAccent, fontSize: 18 })),
            ),
          ),
    menu
      ? h(Menu, {
          c,
          close: () => setMenu(false),
          items: [
            ['Search in this chat', () => setQuery('')],
            ...(conv ? [[pinned ? 'Unpin chat' : 'Pin chat', togglePin] as const] : []),
            ...(conv && muted != null && toggleMute ? [[muted ? 'Unmute this chat' : 'Mute this chat', toggleMute] as const] : []),
            ...(conv && email ? [['Email me a copy', email] as const] : []),
            ...(conv && !ended ? [['End chat', () => void chat.end()] as const] : []),
          ],
        })
      : null,
    chosen ? h(Menu, { c, close: () => setChosen(null), items: actions(chosen), top: canReact(chosen) ? picker(chosen) : null }) : null,
  );
};
