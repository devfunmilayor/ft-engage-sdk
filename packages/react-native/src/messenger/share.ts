import { createElement as h, useEffect, useState } from 'react';
import { View, useColorScheme } from 'react-native';
import type { ChatSnapshot, FtEngageChat } from '@ft-engage/sdk';
import { box, button, colorsFor, tap, txt } from './parts.ts';

/**
 * Screen sharing over your whole app: the consent card when the team asks, the red bar with Stop while it is on, and
 * the team's pointer and highlight. Put it once at the root of your app, above your navigator, with the chat from
 * `useChat` (which sends the masked frames). `EngageMessenger` asks you for it through `screenShare`.
 */
export const EngageScreenShare = ({ chat, top = 44 }: { chat: FtEngageChat | null; top?: number }) => {
  const [snap, setSnap] = useState<ChatSnapshot | null>(chat?.snapshot ?? null);
  const [, redraw] = useState(0);
  const dark = useColorScheme() === 'dark';
  useEffect(() => chat?.subscribe(setSnap), [chat]);
  useEffect(() => {
    if (!snap?.point) return;
    const timer = setTimeout(() => redraw((n) => n + 1), 2000);
    return () => clearTimeout(timer);
  }, [snap?.point?.at]);
  if (!chat || !snap?.screen) return null;
  const c = colorsFor(snap.theme, dark);
  const team = snap.theme.teamName ?? 'the team';
  const percent = (v: number) => `${v * 100}%`;
  return h(
    View,
    { pointerEvents: 'box-none', style: { position: 'absolute', top: 0, left: 0, right: 0, bottom: 0 } },
    snap.screen === 'on' && snap.highlight
      ? h(View, { pointerEvents: 'none', style: { position: 'absolute', left: percent(snap.highlight.x), top: percent(snap.highlight.y), width: percent(snap.highlight.w), height: percent(snap.highlight.h), borderWidth: 3, borderColor: c.accent, borderRadius: 10, backgroundColor: c.soft } })
      : null,
    snap.screen === 'on' && snap.point && Date.now() - snap.point.at < 2000
      ? h(View, { pointerEvents: 'none', style: { position: 'absolute', left: percent(snap.point.x), top: percent(snap.point.y), width: 48, height: 48, marginLeft: -24, marginTop: -24, borderRadius: 24, borderWidth: 4, borderColor: c.accent } })
      : null,
    snap.screen === 'on'
      ? box(
          { marginTop: top, marginHorizontal: 12, flexDirection: 'row', alignItems: 'center', gap: 8, backgroundColor: '#e5484d', borderRadius: 22, paddingLeft: 14, paddingRight: 6, paddingVertical: 6 },
          txt(`Sharing this app with ${team}`, { flex: 1, color: '#ffffff', fontWeight: '600' }, { numberOfLines: 1 }),
          tap('Stop sharing', () => void chat.stopScreenShare(), { backgroundColor: '#ffffff', borderRadius: 18, paddingHorizontal: 16, minHeight: 36, justifyContent: 'center' }, txt('Stop', { color: '#c8322b', fontWeight: '700' })),
        )
      : null,
    snap.screen === 'asked'
      ? box(
          { position: 'absolute', left: 12, right: 12, bottom: 32, backgroundColor: c.bg, borderRadius: 20, padding: 18, gap: 12, borderWidth: 1, borderColor: c.line },
          txt(`${snap.screenAskedBy ?? team} wants to see this app's screen`, { color: c.ink, fontSize: 16.5, fontWeight: '700' }),
          txt('Only this app is shared, never the rest of your phone. Passwords, card details and anything private stay hidden. You can stop at any time.', { color: c.muted }),
          box({ flexDirection: 'row', gap: 10 }, button(c, 'Not now', () => void chat.answerScreenShare(false), true, { flex: 1 }), button(c, 'Share', () => void chat.answerScreenShare(true, ['point', 'highlight']), false, { flex: 1 })),
        )
      : null,
  );
};
