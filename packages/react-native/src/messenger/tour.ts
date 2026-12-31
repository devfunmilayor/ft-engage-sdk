import { createElement as h, useEffect, useState } from 'react';
import { AccessibilityInfo, View, useWindowDimensions } from 'react-native';
import { visibleTabs } from '@ft-engage/sdk';
import type { MessengerSnapshot, Tab } from '@ft-engage/sdk';
import { box, button, tap, txt } from './parts.ts';
import type { Colors } from './parts.ts';

export interface TourStep {
  name: string;
  title: string;
  body: string;
  anchor?: string;
  tab?: Tab;
  inChat?: boolean;
}

/** A step is dropped when its part is switched off; the company's wording replaces ours. */
export const tourSteps = (s: MessengerSnapshot, help: boolean, calls: boolean, share: boolean): TourStep[] => {
  const f = s.features;
  const tabs = visibleTabs(f, help);
  const chats = tabs.includes('chats') && f.chats;
  const steps: Array<TourStep | false> = [
    { name: 'welcome', title: `Welcome to ${s.theme?.teamName ?? 'our'} support`, body: f.assistant ? 'Message us here. Our assistant answers first, and you can ask for a person at any time.' : 'A quick tour of where everything is. It takes under a minute.' },
    chats && f.history && { name: 'history', title: 'Every chat is kept', body: 'Scroll back through past conversations, or search for a word someone said.', anchor: 'history', tab: 'chats' },
    chats && { name: 'newChat', title: 'Start a new chat', body: 'One tap and you are talking to the team.', anchor: 'newChat', tab: 'chats' },
    chats && { name: 'composer', title: 'Say it your way', body: 'Type your message and see when it is read. Card numbers, PINs and codes are hidden.', anchor: 'composer', tab: 'chats', inChat: true },
    chats && calls && { name: 'callButton', title: 'Call from any chat', body: 'The person who answers already knows what you wrote. Calls are recorded.', anchor: 'callButton', tab: 'chats', inChat: true },
    share && calls && f.screenShare && { name: 'share', title: 'Show us what you see', body: "During a call you can share this app's screen. Private values stay hidden and you can stop at any time." },
    tabs.includes('calls') && { name: 'calls', title: 'Your calls in one place', body: 'Missed, received and dialled calls, each with a call back button.', anchor: 'tab-calls', tab: 'calls' },
    tabs.includes('updates') && { name: 'updates', title: 'News from us lands here', body: 'Offers, safety notices and account news, with a badge when unread.', anchor: 'tab-updates', tab: 'updates' },
    tabs.includes('help') && { name: 'help', title: 'Answers without waiting', body: 'Search short articles. If one does not help, chat with us from the same page.', anchor: 'tab-help', tab: 'help' },
    { name: 'done', title: 'You are set', body: 'You can replay this tour from the chats list at any time.' },
  ];
  return steps.filter((x): x is TourStep => !!x).map((x) => ({ ...x, body: f.walkthrough.text[x.name] ?? x.body }));
};

type Box = { x: number; y: number; w: number; h: number };
type Measured = { measureInWindow?: (fn: (x: number, y: number, w: number, h: number) => void) => void };

export const TourOverlay = ({ c, steps, anchors, show, done }: { c: Colors; steps: TourStep[]; anchors: Record<string, unknown>; show: (s: TourStep) => void; done: (status: 'completed' | 'skipped', step: number) => void }) => {
  const [at, setAt] = useState(0);
  const [paused, setPaused] = useState(false);
  const [still, setStill] = useState(true);
  const [hole, setHole] = useState<Box | null>(null);
  const [origin, setOrigin] = useState({ x: 0, y: 0 });
  const [self] = useState<{ node: unknown }>({ node: null });
  const { height } = useWindowDimensions();
  const step = steps[Math.min(at, steps.length - 1)]!;
  useEffect(() => {
    // Someone using a screen reader, or with motion reduced, moves on their own.
    const reader = (AccessibilityInfo as { isScreenReaderEnabled?: () => Promise<boolean> }).isScreenReaderEnabled?.() ?? Promise.resolve(false);
    void Promise.all([reader, AccessibilityInfo.isReduceMotionEnabled()]).then(([a, b]) => setStill(a || b));
  }, []);
  useEffect(() => {
    show(step);
    setHole(null);
    const timer = setTimeout(() => {
      (self.node as Measured | null)?.measureInWindow?.((x, y) => setOrigin({ x, y }));
      (step.anchor ? (anchors[step.anchor] as Measured | null) : null)?.measureInWindow?.((x, y, w, h) => setHole({ x, y, w, h }));
    }, 150);
    return () => clearTimeout(timer);
  }, [step.name]);
  useEffect(() => {
    if (paused || still || at >= steps.length - 1) return;
    const timer = setTimeout(() => setAt(at + 1), 5000);
    return () => clearTimeout(timer);
  }, [at, paused, still]);
  const shade = (style: Record<string, unknown>) => h(View, { style: { position: 'absolute', backgroundColor: 'rgba(0,0,0,0.6)', ...style } });
  const x = hole ? hole.x - origin.x - 6 : 0;
  const y = hole ? hole.y - origin.y - 6 : 0;
  const last = at === steps.length - 1;
  const link = (title: string, run: () => void, color: string) => tap(title, run, { minHeight: 44, justifyContent: 'center', paddingHorizontal: 6 }, txt(title, { color, fontWeight: '600' }));
  return h(
    View,
    {
      ref: (v: unknown) => {
        self.node = v;
      },
      collapsable: false,
      accessibilityViewIsModal: true,
      onAccessibilityEscape: () => done('skipped', at),
      onStartShouldSetResponder: () => true,
      style: { position: 'absolute', top: 0, left: 0, right: 0, bottom: 0, justifyContent: !hole ? 'center' : y > height / 2 ? 'flex-start' : 'flex-end', padding: 20 },
    },
    ...(hole
      ? [
          shade({ left: 0, right: 0, top: 0, height: y }),
          shade({ left: 0, width: x, top: y, height: hole.h + 12 }),
          shade({ left: x + hole.w + 12, right: 0, top: y, height: hole.h + 12 }),
          shade({ left: 0, right: 0, top: y + hole.h + 12, bottom: 0 }),
        ]
      : [shade({ left: 0, right: 0, top: 0, bottom: 0 })]),
    box(
      { backgroundColor: c.bg, borderRadius: 20, padding: 18, gap: 8 },
      txt(`${at + 1} of ${steps.length}`, { color: c.muted, fontSize: 12 }),
      txt(step.title, { color: c.ink, fontSize: 18, fontWeight: '700' }),
      txt(step.body, { color: c.muted }, { accessibilityLiveRegion: 'polite' }),
      box(
        { flexDirection: 'row', alignItems: 'center', gap: 8 },
        link('Skip', () => done('skipped', at), c.muted),
        still ? null : link(paused ? 'Play' : 'Pause', () => setPaused(!paused), c.muted),
        box({ flex: 1 }),
        at > 0
          ? link('Back', () => {
              setPaused(true);
              setAt(at - 1);
            }, c.accentText)
          : null,
        button(c, last ? 'Done' : 'Next', () => (last ? done('completed', at) : setAt(at + 1))),
      ),
    ),
  );
};
