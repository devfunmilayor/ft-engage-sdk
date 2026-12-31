import { createElement as h, useEffect, useState } from 'react';
import { Image, View } from 'react-native';
import { refusalText, timer } from '@ft-engage/sdk';
import type { ChatSnapshot, FtEngageChat, MessengerCall } from '@ft-engage/sdk';
import { avatar, box, button, tap, txt } from './parts.ts';
import type { Colors } from './parts.ts';

const overlay = { position: 'absolute', top: 0, left: 0, right: 0, bottom: 0 } as const;

export const consentSheet = (c: Colors, title: string, body: string, yes: string, agree: () => void, no: () => void) =>
  box(
    { ...overlay, justifyContent: 'flex-end', backgroundColor: 'rgba(0,0,0,0.5)' },
    box(
      { backgroundColor: c.bg, borderTopLeftRadius: 20, borderTopRightRadius: 20, padding: 20, paddingBottom: 32, gap: 12 },
      txt(title, { color: c.ink, fontSize: 18, fontWeight: '700' }, { accessibilityRole: 'header' }),
      txt(body, { color: c.muted }),
      box({ flexDirection: 'row', gap: 10 }, button(c, 'Not now', no, true, { flex: 1 }), button(c, yes, agree, false, { flex: 1 })),
    ),
  );

export const CallScreen = (p: { c: Colors; call: MessengerCall; chat: FtEngageChat; snap: ChatSnapshot; screenShare: boolean; minimise: () => void; share: () => void; answer: () => void; close: () => void }) => {
  const { c, call, snap } = p;
  const [now, setNow] = useState(Date.now());
  useEffect(() => {
    const t = setInterval(() => setNow(Date.now()), 1000);
    return () => clearInterval(t);
  }, []);
  const line =
    call.phase === 'ringing' ? 'Incoming voice call' : call.phase === 'connecting' ? 'Connecting' : call.phase === 'connected' ? timer(Math.max(0, Math.floor((now - (call.connectedAt ?? now)) / 1000))) : call.phase === 'ended' ? 'Call ended' : refusalText(call.refusal ?? '');
  const round = (label: string, glyph: string, fill: string, tint: string, run: () => void) =>
    box({ alignItems: 'center', gap: 6 }, tap(label, run, { width: 64, height: 64, borderRadius: 32, backgroundColor: fill, alignItems: 'center', justifyContent: 'center' }, txt(glyph, { color: tint, fontSize: 24 })), txt(label, { color: c.muted, fontSize: 12 }));
  return h(
    View,
    { accessibilityViewIsModal: true, onStartShouldSetResponder: () => true, style: { ...overlay, backgroundColor: c.bg, padding: 24, alignItems: 'center' } },
    call.phase !== 'ringing' && call.phase !== 'refused' ? tap('Minimise the call', p.minimise, { alignSelf: 'flex-start', width: 44, height: 44, justifyContent: 'center' }, txt('⌄', { color: c.ink, fontSize: 26 })) : box({ height: 44 }),
    snap.agentFrame
      ? box({ flex: 1, alignSelf: 'stretch' }, txt(`${call.name} is showing you their screen`, { color: c.muted, textAlign: 'center' }), h(Image, { accessibilityLabel: `The screen ${call.name} is showing`, source: { uri: snap.agentFrame }, resizeMode: 'contain', style: { flex: 1 } }))
      : box(
          { flex: 1, alignItems: 'center', justifyContent: 'center', gap: 8 },
          avatar(c, call.name, null, 104),
          txt(call.name, { color: c.ink, fontSize: 24, fontWeight: '700' }),
          txt(line, { color: c.muted, textAlign: 'center' }),
          call.phase === 'connected' || call.phase === 'connecting' ? txt('This call is recorded', { color: c.muted, fontSize: 12 }) : null,
          snap.screen === 'on' ? txt('You are sharing this app. Private values stay hidden.', { color: c.red, fontSize: 13, textAlign: 'center' }) : null,
        ),
    box(
      { flexDirection: 'row', justifyContent: 'space-evenly', alignSelf: 'stretch' },
      ...(call.phase === 'ringing'
        ? [round('Decline', '✕', c.red, '#ffffff', () => void call.end(false, 'decline').then(p.close)), round('Answer', '✆', c.green, '#ffffff', p.answer)]
        : call.phase === 'refused'
          ? [button(c, 'Close', p.close)]
          : [
              round(call.muted ? 'Unmute' : 'Mute', call.muted ? '∅' : '●', call.muted ? c.ink : c.alt, call.muted ? c.bg : c.ink, () => call.mute(!call.muted)),
              p.screenShare ? (snap.screen === 'on' ? round('Stop sharing', '▣', c.red, '#ffffff', () => void p.chat.stopScreenShare()) : round('Share screen', '▢', c.alt, c.ink, p.share)) : null,
              round('End', '✕', c.red, '#ffffff', () => void call.end()),
            ]),
    ),
  );
};
