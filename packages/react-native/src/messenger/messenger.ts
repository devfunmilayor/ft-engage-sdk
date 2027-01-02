import { createElement as h, useEffect, useRef, useState } from 'react';
import { Alert, AppState, BackHandler, Linking, PermissionsAndroid, Platform, Pressable, View, useColorScheme, useWindowDimensions } from 'react-native';
import { MessengerCall, MessengerData, visibleTabs } from '@ft-engage/sdk';
import type { CallItem, ChatSnapshot, FtEngageChat, HelpArticle, HelpSource, HistoryItem, InboxMessage, MakeCall, MessengerSnapshot, Tab } from '@ft-engage/sdk';
import { CallScreen, consentSheet } from './call.ts';
import { ArticleView, ChatsTab, HelpTab, callDetail, callsTab, topicsView, updateDetail, updatesTab } from './lists.ts';
import { badge, blank, box, colorsFor, header, tap, txt } from './parts.ts';
import { Thread } from './thread.ts';
import { TicketView, ticketsView } from './tickets.ts';
import type { Pickers } from './thread.ts';
import { TourOverlay, tourSteps } from './tour.ts';
import type { TourStep } from './tour.ts';

export interface EngageMessengerProps {
  /** The chat from `useChat(engage, chatKey).chat`, which also sends masked frames while the screen is shared. */
  chat: FtEngageChat | null;
  onClose?: () => void;
  help?: HelpSource;
  /** Opens the action of an update; without it `https` links open in the browser. */
  onOpenUpdate?: (message: InboxMessage, link: string | null) => void;
  tab?: Tab;
  /** Your own file picker, camera and recorder. A button shows only when you give one. */
  pickers?: Pickers;
  /** Your clipboard, such as `setStringAsync` from `expo-clipboard`. Copy shows on a message only when you give it. */
  copy?: (text: string) => void;
  /**
   * Voice calls. With `react-native-webrtc` installed and `registerGlobals()` called, they work as they are; give
   * `makeCall` to use another voice library. Without either there are no call buttons.
   */
  makeCall?: MakeCall;
  /** True when `EngageScreenShare` is placed at your app's root, so the person can offer their screen from a call. */
  screenShare?: boolean;
  /** The screen's safe areas, for example `useSafeAreaInsets()`. */
  insets?: { top?: number; bottom?: number };
}

type Detail = { kind: 'thread' } | { kind: 'tickets' } | { kind: 'ticket'; id: string } | { kind: 'update'; id: string } | { kind: 'article'; article: HelpArticle } | { kind: 'call'; call: CallItem } | { kind: 'topics' } | null;

const TITLES: Record<Tab, string> = { chats: 'Chats', calls: 'Calls', updates: 'Updates', help: 'Help' };
const GLYPHS: Record<Tab, string> = { chats: '✉', calls: '✆', updates: '♪', help: '?' };

/** The one call in this process. It outlives the messenger screen, so coming back finds it again. */
let live: { call: MessengerCall; minimised: boolean } | null = null;
const watchers = new Set<() => void>();
const changed = () => watchers.forEach((w) => w());
const drop = () => {
  live = null;
  changed();
};

const microphone = async () => {
  if (Platform.OS !== 'android') return true;
  return (await PermissionsAndroid.request('android.permission.RECORD_AUDIO')) === 'granted';
};

const startCall = (data: MessengerData, name: string, ringingId: string | null, make: MakeCall | undefined) => {
  const call = new MessengerCall(data, name, ringingId, make);
  call.onChange = () => {
    if (call.phase === 'ended' && live?.call === call) {
      setTimeout(() => {
        if (live?.call !== call) return;
        if (call.data.chat.snapshot.screen) void call.data.chat.stopScreenShare();
        drop();
        call.data.overview(['chats', 'calls']);
      }, 900);
    }
    changed();
  };
  live = { call, minimised: false };
  changed();
  return call;
};

/** Chats, calls, updates and help in one place, with a first-run walkthrough. Render it as a full screen. */
export const EngageMessenger = (props: EngageMessengerProps) => {
  const [data, setData] = useState<MessengerData | null>(null);
  useEffect(() => {
    if (!props.chat) return;
    const next = new MessengerData(props.chat);
    setData(next);
    return () => next.dispose();
  }, [props.chat]);
  return data && props.chat === data.chat ? h(Messenger, { ...props, data }) : null;
};

const Messenger = (props: EngageMessengerProps & { data: MessengerData }) => {
  const { data } = props;
  const chat = data.chat;
  const [s, setS] = useState<MessengerSnapshot>(data.snapshot);
  const [snap, setSnap] = useState<ChatSnapshot>(chat.snapshot);
  const [chosen, setChosen] = useState<Tab | null>(props.tab ?? null);
  const [detail, setDetail] = useState<Detail>(null);
  const [touring, setTouring] = useState<TourStep[] | null>(null);
  const [consent, setConsent] = useState<{ title: string; body: string; yes: string; run: () => void } | null>(null);
  const [anchors] = useState<Record<string, unknown>>({});
  const [, redraw] = useState(0);
  const c = colorsFor(s.theme?.accent ? s.theme : snap.theme, useColorScheme() === 'dark');
  const help = props.help ?? (s.features.help ? data.servedHelp : undefined);
  const tabs = visibleTabs(s.features, !!help);
  /** A tablet, or a phone on its side with room for the list and the open chat together. */
  const wide = useWindowDimensions().width >= 720;
  const wanted = chosen ?? s.features.tabs.first;
  const current: Tab = wanted && tabs.includes(wanted) ? wanted : tabs[0]!;
  const voice = !!props.makeCall || typeof (globalThis as { RTCPeerConnection?: unknown }).RTCPeerConnection !== 'undefined';
  const canCall = voice && !!data.link && s.features.calls && s.features.customerCalls && s.status === 'ready';
  const intercept = useRef<(() => boolean) | null>(null);
  const goBack = useRef<() => boolean>(() => false);
  /** Android's back button steps out of what is open before it leaves the messenger. */
  goBack.current = () => {
    if (consent) setConsent(null);
    else if (live && !live.minimised) {
      // A ringing or refused call has its own buttons, so back does nothing there.
      if (live.call.phase !== 'ringing' && live.call.phase !== 'refused') {
        live.minimised = true;
        changed();
      }
    } else if (touring) {
      setTouring(null);
      show(null);
    } else if (detail?.kind === 'thread' && intercept.current?.()) return true;
    else if (detail?.kind === 'ticket') showTickets();
    else if (detail) show(null);
    else return false;
    return true;
  };
  useEffect(() => {
    const back = BackHandler.addEventListener('hardwareBackPress', () => goBack.current());
    return () => back.remove();
  }, []);
  const mark = (name: string) => (node: unknown) => {
    if (node) anchors[name] = node;
  };

  useEffect(() => {
    chat.showsAgentScreen = true;
    const watcher = () => redraw((n) => n + 1);
    watchers.add(watcher);
    const stopData = data.subscribe(setS);
    const stopChat = chat.subscribe(setSnap);
    void data.start();
    const app = AppState.addEventListener('change', (state) => {
      if (state === 'active') data.overview(['chats', 'calls', 'inbox', 'tickets', 'settings', 'presence']);
    });
    return () => {
      watchers.delete(watcher);
      stopData();
      stopChat();
      app.remove();
      chat.leaveView();
      chat.showsAgentScreen = false;
    };
  }, [data]);

  const load = (tab: Tab) => {
    const f = data.snapshot.features;
    if (tab === 'chats' && f.history) void data.loadHistory();
    if (tab === 'calls' && f.calls && f.history) void data.loadCalls().then(() => data.seeCalls());
    if (tab === 'updates' && f.inbox) void data.loadInbox();
  };
  const show = (next: Detail) => {
    setDetail(next);
    if (next?.kind !== 'thread') chat.leaveView();
  };
  const showTab = (tab: Tab) => {
    setChosen(tab);
    show(null);
    load(tab);
  };
  const showTickets = () => {
    show({ kind: 'tickets' });
    void data.loadTickets();
  };
  const openChat = (id: string) => {
    setChosen('chats');
    setDetail({ kind: 'thread' });
    void chat.view(id);
  };
  const newChat = () => {
    const unfinished = data.snapshot.history?.find((x) => x.state !== 'ended' && x.thisDevice !== false);
    if (unfinished) return openChat(unfinished.id);
    const conv = chat.snapshot.conversation;
    if ((!conv || conv.state === 'ended') && data.snapshot.features.topics?.length) return show({ kind: 'topics' });
    startChat();
  };
  const startChat = (topic?: { id: string; title: string }) => {
    const conv = chat.snapshot.conversation;
    if (!conv || conv.state === 'ended') chat.openNewConversation();
    setChosen('chats');
    setDetail({ kind: 'thread' });
    if (topic) chat.send(topic.title, { topicId: topic.id });
  };
  const openArticle = (entry: HelpArticle) => {
    setDetail({ kind: 'article', article: entry });
    void help?.article?.(entry.id).then((full) => setDetail((now) => (now?.kind === 'article' && now.article.id === entry.id ? { kind: 'article', article: full } : now)), () => undefined);
  };
  const placeCall = (conversationId: string | null) => {
    if (live) return;
    setConsent({
      title: 'This call is recorded',
      body: 'We keep recordings to check the quality of our help. Never say your PIN or a one-time code.',
      yes: 'Agree and call',
      run: () =>
        void (async () => {
          if (!(await microphone())) return Alert.alert('Allow the microphone to talk to the team.');
          if (conversationId && chat.snapshot.conversation?.id !== conversationId) await chat.view(conversationId);
          const conv = chat.snapshot.conversation;
          if (!conv || conv.state !== 'agent') {
            if (!conv || conv.state === 'ended') newChat();
            else openChat(conv.id);
            if (!chat.snapshot.conversation) chat.send('Please call me.');
            else await chat.talkToPerson();
            return Alert.alert(data.snapshot.teamOnline === false ? 'Nobody is online. Leave a message and we will reply.' : 'We are finding a person. Call once they join.');
          }
          await startCall(data, conv.agentName ?? data.snapshot.theme?.teamName ?? 'Support', null, props.makeCall).start(conv.id);
        })(),
    });
  };
  const replay = () => {
    show(null);
    setTouring(tourSteps(data.snapshot, !!help, canCall, !!props.screenShare));
  };

  useEffect(() => {
    if (s.status === 'loading') return;
    load(current);
    if (s.status === 'ready') void data.tourDue().then((due) => due && replay());
  }, [s.status === 'loading']);
  useEffect(() => {
    const incoming = s.call;
    const rings = incoming?.status === 'ringing' && incoming.startedBy === 'agent';
    if (rings && !live && voice) startCall(data, incoming.agentName ?? s.theme?.teamName ?? 'Support', incoming.id, props.makeCall);
    else if (!rings && live?.call.phase === 'ringing') void live.call.end(true);
  }, [s.call?.id, s.call?.status]);

  const list = () => {
    const team = s.theme?.teamName ?? 'Support';
    const stopped = s.status === 'paused' || s.status === 'signin';
    if ((current === 'chats' && !s.features.chats) || (stopped && (current === 'chats' || current === 'calls'))) {
      return box(
        { flex: 1 },
        header(c, TITLES[current], props.onClose),
        s.status === 'signin' ? blank(c, 'Chats could not be opened', `We could not confirm your account with ${team}. Your history is safe.`, 'Try again', () => void data.reload()) : blank(c, stopped ? `${team} chat is paused` : 'Chat is not available', 'Your history is safe. Help articles and updates still work.'),
      );
    }
    if (current === 'chats') {
      // Without history the company keeps only the open chat and the ones this device already holds.
      const rows: HistoryItem[] | null = s.features.history
        ? s.history
        : [snap.conversation, ...snap.earlier].flatMap((x) => (x ? [{ id: x.id, title: null, state: x.state, agentName: x.agentName ?? null, agentAvatarUrl: null, agentOnline: null, lastMessage: null, unread: 0, lastMessageAt: '' }] : []));
      return h(ChatsTab, { c, s, rows, onClose: props.onClose, open: openChat, newChat, replay, tickets: s.features.tickets ? showTickets : null, search: (q: string) => void data.loadHistory(q), more: () => void data.loadHistory(s.query, true), mark, retry: () => void data.reload() });
    }
    if (current === 'calls') return callsTab(c, s, props.onClose, (f) => void data.loadCalls(f), () => void data.loadCalls(s.filter, true), canCall ? placeCall : null, (call) => setDetail({ kind: 'call', call }));
    if (current === 'updates') {
      return updatesTab(c, s, props.onClose, (ids) => void data.readInbox(ids), (m) => {
        if (!m.read) void data.readInbox([m.id]);
        setDetail({ kind: 'update', id: m.id });
      });
    }
    return h(HelpTab, { c, help, onClose: props.onClose, open: openArticle, chat: s.features.chats ? newChat : null });
  };

  const page = () => {
    if (detail?.kind === 'thread') return h(Thread, { c, chat, snap, team: s.theme?.teamName, back: () => showTab('chats'), call: canCall ? () => placeCall(snap.conversation?.id ?? null) : null, attachments: s.features.attachments, voiceNotes: s.features.voiceNotes, pickers: props.pickers ?? {}, pinned: !!snap.conversation && s.pins.includes(snap.conversation.id), togglePin: () => snap.conversation && void data.togglePin(snap.conversation.id), mark, copy: props.copy, intercept, offset: props.insets?.top ?? 0, reactions: !!s.features.reactions, muted: s.features.mute && snap.conversation ? !!s.features.mutedChats?.includes(snap.conversation.id) : null, toggleMute: () => snap.conversation && void data.setMuted(snap.conversation.id, !s.features.mutedChats?.includes(snap.conversation.id)), email: s.features.emailCopy && snap.conversation ? () => void data.emailChat(snap.conversation!.id).then((line) => Alert.alert(line)) : null });
    if (detail?.kind === 'topics') return topicsView(c, data.snapshot.features.topics ?? [], () => show(null), startChat);
    if (detail?.kind === 'tickets') return ticketsView(c, s, () => show(null), (id) => show({ kind: 'ticket', id }), () => void data.loadTickets(), () => void data.loadTickets(true));
    if (detail?.kind === 'ticket') return h(TicketView, { key: detail.id, c, data, id: detail.id, changed: s.ticketsChanged, back: showTickets, openChat });
    if (detail?.kind === 'update') {
      return updateDetail(c, s.inbox?.find((m) => m.id === detail.id), () => show(null), (m, link) => {
        if (props.onOpenUpdate) props.onOpenUpdate(m, link);
        else if (link?.startsWith('https://')) void Linking.openURL(link);
      });
    }
    if (detail?.kind === 'article') return h(ArticleView, { c, article: detail.article, back: () => show(null), help, chat: s.features.chats ? newChat : null });
    if (detail?.kind === 'call') return callDetail(c, detail.call, () => show(null), canCall ? () => placeCall(detail.call.conversationId) : null, () => openChat(detail.call.conversationId));
    return wide ? null : list();
  };

  const counts: Record<Tab, number | null> = { chats: s.badges.chats, calls: s.badges.missedCalls, updates: s.badges.inbox, help: null };
  const tabBar = (!detail || wide) && tabs.length > 1
      ? box(
          { flexDirection: 'row', borderTopWidth: 1, borderTopColor: c.line, paddingTop: 6, paddingBottom: props.insets?.bottom ?? 6 },
          ...tabs.map((t) =>
            h(
              Pressable,
              { key: t, ref: mark(`tab-${t}`), accessibilityRole: 'tab', accessibilityState: { selected: t === current }, accessibilityLabel: counts[t] ? `${TITLES[t]}, ${counts[t]} new` : TITLES[t], onPress: () => showTab(t), style: { flex: 1, minHeight: 52, alignItems: 'center' } },
              box({ flexDirection: 'row' }, txt(GLYPHS[t], { color: t === current ? c.accentText : c.muted, fontSize: 20, backgroundColor: t === current ? c.soft : 'transparent', paddingHorizontal: 14, borderRadius: 12 }), counts[t] ? badge(counts[t]!, c.red) : null),
              txt(TITLES[t], { color: t === current ? c.accentText : c.muted, fontSize: 12, fontWeight: '600' }),
            ),
          ),
        )
      : null;
  return h(
    View,
    { style: { flex: 1, backgroundColor: c.bg, paddingTop: props.insets?.top ?? 0 } },
    live?.minimised
      ? tap(`On a call with ${live.call.name}, tap to return`, () => {
          if (live) live.minimised = false;
          changed();
        }, { backgroundColor: c.green, padding: 12, alignItems: 'center' }, txt(`On a call with ${live.call.name}, tap to return`, { color: '#ffffff', fontWeight: '600' }))
      : null,
    s.status === 'offline' ? txt('No network. Showing what is saved on this device.', { color: c.ink, backgroundColor: c.alt, padding: 8, fontSize: 12.5, textAlign: 'center' }) : null,
    wide
      ? box(
          { flex: 1, flexDirection: 'row' },
          box({ width: 340, borderRightWidth: 1, borderRightColor: c.line }, box({ flex: 1 }, list()), tabBar),
          box({ flex: 1 }, page() ?? blank(c, 'Nothing selected', 'Pick something from the list.')),
        )
      : box({ flex: 1 }, page()),
    wide ? null : tabBar,
    live && !live.minimised
      ? h(CallScreen, {
          c,
          call: live.call,
          chat,
          snap,
          screenShare: !!props.screenShare && s.features.screenShare,
          minimise: () => {
            if (live) live.minimised = true;
            changed();
          },
          share: () =>
            setConsent({
              title: "Share this app's screen?",
              body: `${live?.call.name} will see only this app, never the rest of your phone. Passwords, card details and anything private stay hidden. You can stop at any time.`,
              yes: 'Share',
              run: () => {
                if (live) live.minimised = true;
                changed();
                void chat.shareScreen(['point', 'highlight']);
              },
            }),
          answer: () => {
            const call = live?.call;
            if (call) void microphone().then((ok) => (ok ? call.answer() : undefined));
          },
          close: drop,
        })
      : null,
    touring
      ? h(TourOverlay, {
          c,
          steps: touring,
          anchors,
          show: (step: TourStep) => {
            if (step.tab) setChosen(step.tab);
            setDetail(step.inChat ? { kind: 'thread' } : null);
          },
          done: (status: 'completed' | 'skipped', step: number) => {
            setTouring(null);
            show(null);
            void data.saveTour(status, step);
          },
        })
      : null,
    consent
      ? consentSheet(c, consent.title, consent.body, consent.yes, () => {
          setConsent(null);
          consent.run();
        }, () => setConsent(null))
      : null,
  );
};
