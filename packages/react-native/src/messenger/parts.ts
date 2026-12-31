import { createElement as h, useEffect, useState } from 'react';
import { AccessibilityInfo, Animated, Image, Pressable, Text, View } from 'react-native';
import type { ChatTheme } from '@ft-engage/sdk';

export type Node = unknown;

export interface Colors {
  accent: string;
  onAccent: string;
  accentText: string;
  bg: string;
  alt: string;
  line: string;
  ink: string;
  muted: string;
  red: string;
  green: string;
  online: string;
  soft: string;
}

const channel = (hex: string, at: number) => parseInt(hex.slice(at, at + 2), 16);
const luminance = (hex: string) => {
  const lin = (v: number) => (v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4);
  return 0.2126 * lin(channel(hex, 1) / 255) + 0.7152 * lin(channel(hex, 3) / 255) + 0.0722 * lin(channel(hex, 5) / 255);
};
const contrast = (a: string, b: string) => {
  const [x, y] = [luminance(a) + 0.05, luminance(b) + 0.05];
  return x > y ? x / y : y / x;
};
const toward = (hex: string, to: number) => `#${[1, 3, 5].map((i) => Math.round(channel(hex, i) + (to - channel(hex, i)) * 0.1).toString(16).padStart(2, '0')).join('')}`;

export const colorsFor = (theme: ChatTheme | null | undefined, dark: boolean): Colors => {
  const sent = theme?.accent;
  const accent = sent && /^#[0-9a-fA-F]{6}$/.test(sent) ? sent : '#0e7c66';
  const bg = dark ? '#15181a' : '#ffffff';
  let accentText = accent;
  for (let i = 0; i < 20 && contrast(accentText, bg) < 4.5; i++) accentText = toward(accentText, dark ? 255 : 0);
  return {
    accent,
    accentText,
    onAccent: luminance(accent) > 0.4 ? '#13181b' : '#ffffff',
    bg,
    alt: dark ? '#1d2124' : '#f3f5f6',
    line: dark ? '#2b3034' : '#e3e7e9',
    ink: dark ? '#eef1f2' : '#13181b',
    muted: dark ? '#a3adb3' : '#596268',
    red: dark ? '#ff7a72' : '#c8322b',
    green: '#13803f',
    online: '#22a861',
    soft: `${accent}${dark ? '3d' : '1c'}`,
  };
};

export const txt = (text: Node, style: Record<string, unknown>, props: Record<string, unknown> = {}) => h(Text, { style, ...props }, text);
export const box = (style: unknown, ...children: Node[]) => h(View, { style }, ...children);
export const tap = (label: string, onPress: () => void, style: unknown, ...children: Node[]) =>
  h(Pressable, { accessibilityRole: 'button', accessibilityLabel: label, onPress, style }, ...children);

export const button = (c: Colors, title: string, onPress: () => void, ghost = false, extra: Record<string, unknown> = {}) =>
  tap(
    title,
    onPress,
    { minHeight: 46, borderRadius: 10, paddingHorizontal: 18, alignItems: 'center', justifyContent: 'center', ...(ghost ? { borderWidth: 1, borderColor: c.line } : { backgroundColor: c.accent }), ...extra },
    txt(title, { color: ghost ? c.ink : c.onAccent, fontWeight: '600' }),
  );

export const badge = (count: number, fill: string, on = '#ffffff') =>
  box({ minWidth: 19, height: 19, borderRadius: 10, paddingHorizontal: 5, backgroundColor: fill, alignItems: 'center', justifyContent: 'center' }, txt(count > 99 ? '99+' : String(count), { color: on, fontSize: 11, fontWeight: '700' }));

export const avatar = (c: Colors, name: string | null | undefined, url: string | null | undefined, size = 44, online?: boolean | null) =>
  box(
    { width: size, height: size },
    box(
      { width: size, height: size, borderRadius: size / 2, backgroundColor: c.accent, alignItems: 'center', justifyContent: 'center', overflow: 'hidden' },
      url && url.startsWith('https://') ? h(Image, { source: { uri: url }, style: { width: size, height: size } }) : txt((name ?? '').trim().slice(0, 1).toUpperCase() || '✦', { color: c.onAccent, fontWeight: '700', fontSize: size * 0.4 }),
    ),
    online === true && h(View, { accessibilityLabel: 'Online', style: { position: 'absolute', right: 0, bottom: 0, width: size * 0.28, height: size * 0.28, borderRadius: size, backgroundColor: c.online, borderWidth: 2, borderColor: c.bg } }),
  );

export const chips = (c: Colors, labels: string[], selected: number, pick: (i: number) => void) =>
  box(
    { flexDirection: 'row', flexWrap: 'wrap', gap: 8, paddingHorizontal: 16, paddingVertical: 8 },
    ...labels.map((label, i) =>
      h(
        Pressable,
        { key: label, accessibilityRole: 'tab', accessibilityState: { selected: i === selected }, onPress: () => pick(i), style: { minHeight: 40, paddingHorizontal: 16, borderRadius: 20, borderWidth: 1, justifyContent: 'center', borderColor: i === selected ? c.ink : c.line, backgroundColor: i === selected ? c.ink : c.bg } },
        txt(label, { color: i === selected ? c.bg : c.ink, fontSize: 14 }),
      ),
    ),
  );

export const blank = (c: Colors, title: string, body: string, action?: string, run: () => void = () => undefined) =>
  box(
    { alignItems: 'center', gap: 10, padding: 32 },
    txt(title, { color: c.ink, fontSize: 17, fontWeight: '600', textAlign: 'center' }),
    txt(body, { color: c.muted, textAlign: 'center' }),
    action ? button(c, action, run) : null,
  );

/** Loading rows that breathe, or sit still when the person reduces motion. */
export const SkeletonRows = ({ c, rows = 6 }: { c: Colors; rows?: number }) => {
  const [value] = useState(() => new Animated.Value(0));
  useEffect(() => {
    let live = true;
    let timer: ReturnType<typeof setInterval> | null = null;
    void AccessibilityInfo.isReduceMotionEnabled().then((reduce) => {
      if (reduce || !live) return;
      let up = false;
      const step = () => {
        up = !up;
        Animated.timing(value, { toValue: up ? 1 : 0, duration: 700, useNativeDriver: true }).start();
      };
      step();
      timer = setInterval(step, 700);
    });
    return () => {
      live = false;
      if (timer) clearInterval(timer);
    };
  }, []);
  const bar = (width: number, height: number, radius: number) => box({ width, height, borderRadius: radius, backgroundColor: c.line });
  return h(
    Animated.View,
    { accessibilityLabel: 'Loading', style: { opacity: value.interpolate({ inputRange: [0, 1], outputRange: [1, 0.45] }) } },
    ...Array.from({ length: rows }, (_, i) => h(View, { key: i, style: { flexDirection: 'row', gap: 12, paddingHorizontal: 16, paddingVertical: 12 } }, bar(44, 44, 22), box({ gap: 8 }, bar(150, 14, 6), bar(230, 12, 6)))),
  );
};

export const header = (c: Colors, title: string, onClose: (() => void) | undefined, ...actions: Node[]) =>
  box(
    { flexDirection: 'row', alignItems: 'center', gap: 10, paddingLeft: 16, paddingRight: 6, paddingVertical: 8 },
    txt(title, { flex: 1, color: c.ink, fontSize: 24, fontWeight: '700' }, { accessibilityRole: 'header', numberOfLines: 1 }),
    ...actions,
    onClose ? tap('Close support', onClose, { width: 44, height: 44, alignItems: 'center', justifyContent: 'center' }, txt('✕', { color: c.ink, fontSize: 18 })) : null,
  );

export const backHeader = (c: Colors, title: string, back: () => void, ...actions: Node[]) =>
  box(
    { flexDirection: 'row', alignItems: 'center', paddingHorizontal: 4, paddingVertical: 6 },
    tap('Back', back, { width: 44, height: 44, alignItems: 'center', justifyContent: 'center' }, txt('‹', { color: c.ink, fontSize: 28 })),
    txt(title, { flex: 1, color: c.ink, fontSize: 17, fontWeight: '700' }, { numberOfLines: 1 }),
    ...actions,
  );
