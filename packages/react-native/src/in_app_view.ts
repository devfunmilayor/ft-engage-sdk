import { createElement as h, useEffect, useMemo, useState } from 'react';
import { Image, Linking, Modal, Pressable, Text, View } from 'react-native';
import type { FtEngage, InAppMessage } from '@ft-engage/sdk';
import { inAppController } from './in_app_controller.ts';

export interface InAppStyle {
  accent?: string;
  background?: string;
  text?: string;
  radius?: number;
}

const JUSTIFY = { top: 'flex-start', center: 'center', bottom: 'flex-end' } as const;

/** Draws in-app messages built in the console. Put it once near the root of your app. */
export const EngageInApp = ({ engage, style = {}, onOpenUrl }: { engage: FtEngage; style?: InAppStyle; onOpenUrl?: (url: string) => void }) => {
  const [message, setMessage] = useState<InAppMessage | null>(null);
  const controller = useMemo(() => inAppController(engage, onOpenUrl ?? ((url) => void Linking.openURL(url))), [engage, onOpenUrl]);
  useEffect(() => controller.watch(setMessage), [controller]);
  if (!message) return null;
  const s = { accent: '#5b5bf6', background: '#ffffff', text: '#14161c', radius: 16, ...style };
  const act = (how: 'clicked' | 'dismissed') => controller.act(message, how, setMessage);
  const parts = message.parts.map((part) => {
    if (part === 'image' && message.imageUrl) {
      return h(Image, { key: 'image', source: { uri: message.imageUrl }, accessibilityIgnoresInvertColors: true, style: { width: '100%', height: 160, borderRadius: Math.max(0, s.radius - 6), marginBottom: 12 } });
    }
    if (part === 'title') return h(Text, { key: 'title', accessibilityRole: 'header', style: { fontSize: 18, fontWeight: '700', color: s.text, marginBottom: 6 } }, message.title);
    if (part === 'body') return h(Text, { key: 'body', style: { fontSize: 14, lineHeight: 21, color: s.text, opacity: 0.85, marginBottom: 12 } }, message.body);
    if (part === 'button' && message.buttonLabel) {
      return h(
        Pressable,
        { key: 'button', accessibilityRole: 'button', onPress: () => act('clicked'), style: { backgroundColor: s.accent, borderRadius: 10, paddingVertical: 12, alignItems: 'center' } },
        h(Text, { style: { color: '#fff', fontWeight: '650' } }, message.buttonLabel),
      );
    }
    return null;
  });
  const close = h(
    Pressable,
    { key: 'close', accessibilityRole: 'button', accessibilityLabel: 'Close', hitSlop: 12, onPress: () => act('dismissed'), style: { position: 'absolute', top: 8, right: 12 } },
    h(Text, { style: { fontSize: 22, color: s.text, opacity: 0.6 } }, '×'),
  );
  const card = h(
    View,
    { accessibilityViewIsModal: message.layout === 'modal', style: { width: '100%', maxWidth: 420, backgroundColor: s.background, borderRadius: s.radius, padding: 20, shadowColor: '#000', shadowOpacity: 0.25, shadowRadius: 24, elevation: 12 } },
    ...parts,
    close,
  );
  return h(
    Modal,
    { transparent: true, visible: true, animationType: 'fade', onRequestClose: () => act('dismissed') },
    h(
      Pressable,
      {
        onPress: message.layout === 'modal' ? () => act('dismissed') : undefined,
        style: { flex: 1, padding: 16, justifyContent: JUSTIFY[message.position], alignItems: 'center', backgroundColor: message.layout === 'modal' ? 'rgba(0,0,0,0.45)' : 'transparent' },
      },
      h(Pressable, { onPress: () => undefined, style: { width: '100%', alignItems: 'center' } }, card),
    ),
  );
};
