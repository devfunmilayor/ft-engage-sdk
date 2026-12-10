import { createElement as h, useEffect, useMemo, useState } from 'react';
import { AccessibilityInfo, Animated, Image, Linking, Modal, PermissionsAndroid, Platform, Pressable, StyleSheet, Text, View, useColorScheme } from 'react-native';
import type { ActionHandler, DesignLayout, FtEngage, InAppDesign, InAppMessage } from '@ft-engage/sdk';
import { Block } from './in_app_blocks.ts';
import type { BlockContext, Look } from './in_app_blocks.ts';
import { inAppController } from './in_app_controller.ts';
import type { CustomInApp, InAppControllerOptions } from './in_app_controller.ts';

export interface InAppStyle {
  accent?: string;
  background?: string;
  text?: string;
  radius?: number;
}

export interface EngageInAppProps {
  engage: FtEngage;
  style?: InAppStyle;
  /** Opens links your app does not handle in `onAction`. Defaults to `Linking.openURL`. */
  onOpenUrl?: (url: string) => void;
  /** Called for `openScreen`, `openUrl`, `deepLink`, `openChat` and `pushPermission`. Return true when your app handled it. */
  onAction?: ActionHandler;
  /** Draws designs whose layout is `custom`; you report taps and the close through what it gives you. */
  onCustom?: (info: CustomInApp) => void;
  /** React Native has no clipboard of its own: pass one, for example `Clipboard.setString` from `@react-native-clipboard/clipboard`. */
  onCopy?: (text: string) => void | Promise<unknown>;
  /** Asks for notification permission; on Android 13+ the SDK asks by itself when this is not set. */
  onRequestPush?: () => void | Promise<unknown>;
}

const JUSTIFY = { top: 'flex-start', center: 'center', bottom: 'flex-end' } as const;
const OUTSIDE: DesignLayout[] = ['modal', 'sheet', 'carousel', 'image'];

const looks = (dark: boolean, style: InAppStyle, design: InAppDesign | null): Look => {
  const s = design?.style ?? {};
  const background = s.background ?? style.background ?? (dark ? '#16181d' : '#ffffff');
  const text = s.text ?? style.text ?? (dark ? '#f2f3f5' : '#14161c');
  return {
    accent: s.accent ?? style.accent ?? '#5b5bf6',
    background,
    text,
    buttonText: s.buttonText ?? '#ffffff',
    radius: s.radius ?? style.radius ?? 16,
    line: dark ? 'rgba(242,243,245,0.18)' : 'rgba(20,22,28,0.16)',
  };
};

const Entrance = ({ kind, children }: { kind: 'fade' | 'slide' | 'pop' | 'none'; children: unknown }) => {
  const value = useMemo(() => new Animated.Value(kind === 'none' ? 1 : 0), [kind]);
  useEffect(() => {
    if (kind === 'none') return;
    let alive = true;
    void AccessibilityInfo.isReduceMotionEnabled()
      .catch(() => false)
      .then((reduce) => {
        if (alive) Animated.timing(value, { toValue: 1, duration: reduce ? 0 : 220, useNativeDriver: true }).start();
      });
    return () => {
      alive = false;
    };
  }, [kind, value]);
  const transform =
    kind === 'slide' ? [{ translateY: value.interpolate({ inputRange: [0, 1], outputRange: [24, 0] }) }] : kind === 'pop' ? [{ scale: value.interpolate({ inputRange: [0, 1], outputRange: [0.96, 1] }) }] : [];
  return h(Animated.View, { style: { width: '100%', alignItems: 'center', opacity: value, transform } }, children);
};

/** Where a card sits: a banner floats over your app and lets touches through around it; everything else is a modal. */
const Frame = (p: { banner: boolean; position: 'top' | 'center' | 'bottom'; overlay: number; fullscreen: boolean; sheet: boolean; dismissOutside: boolean; onDismiss: () => void; children: unknown }) => {
  if (p.banner) {
    return h(View, { pointerEvents: 'box-none', style: { ...StyleSheet.absoluteFillObject, padding: 12, justifyContent: JUSTIFY[p.position] } }, h(View, { pointerEvents: 'box-none', style: { alignItems: 'center' } }, p.children));
  }
  return h(
    Modal,
    { transparent: true, visible: true, animationType: 'fade', onRequestClose: p.onDismiss },
    h(
      Pressable,
      {
        onPress: p.dismissOutside ? p.onDismiss : undefined,
        style: { flex: 1, padding: p.fullscreen || p.sheet ? 0 : 16, justifyContent: p.fullscreen ? 'center' : JUSTIFY[p.position], alignItems: 'center', backgroundColor: p.fullscreen ? 'transparent' : `rgba(0,0,0,${p.overlay})` },
      },
      h(Pressable, { onPress: () => undefined, style: { width: '100%', alignItems: 'center', ...(p.fullscreen ? { flex: 1 } : {}) } }, p.children),
    ),
  );
};

const DesignCard = ({ message, design, look, controller }: { message: InAppMessage; design: InAppDesign; look: Look; controller: ReturnType<typeof inAppController> }) => {
  const [page, setPage] = useState(0);
  const last = design.pages.length - 1;
  const ui = useMemo(() => ({ page: (n: number) => setPage(Math.max(0, Math.min(last, n))) }), [last]);
  const swipe = useMemo(() => ({ x: 0 }), []);
  const ctx: BlockContext = {
    look,
    press: (actions, label) => void controller.press(message, actions, label, ui),
    rate: (event, value) => controller.rate(message, event, value),
    copy: (text) => controller.copy(message, text, ui),
  };
  const layout = design.layout;
  const close = design.style.closeButton === false
    ? null
    : h(
        Pressable,
        {
          key: 'close',
          accessibilityRole: 'button',
          accessibilityLabel: 'Close',
          hitSlop: 12,
          onPress: () => controller.dismiss(message),
          style: { position: 'absolute', top: 8, right: 12, ...(layout === 'image' ? { backgroundColor: 'rgba(0,0,0,0.5)', borderRadius: 16, width: 32, height: 32, alignItems: 'center', justifyContent: 'center', top: 8, right: 8 } : {}) },
        },
        h(Text, { style: { fontSize: 22, color: layout === 'image' ? '#fff' : look.text, opacity: layout === 'image' ? 1 : 0.6 } }, '×'),
      );
  const pages = design.pages[page]?.blocks ?? [];
  const dots =
    layout === 'carousel' && design.pages.length > 1
      ? h(
          View,
          { style: { flexDirection: 'row', justifyContent: 'center', marginTop: 6 } },
          ...design.pages.map((_p, i) =>
            h(Pressable, { key: `d${i}`, accessibilityRole: 'button', accessibilityLabel: `Page ${i + 1} of ${design.pages.length}`, accessibilityState: { selected: i === page }, hitSlop: 8, onPress: () => ui.page(i), style: { width: i === page ? 20 : 8, height: 8, borderRadius: 4, marginHorizontal: 3, backgroundColor: i === page ? look.accent : look.line } }),
          ),
        )
      : null;
  const heading = design.pages[0]?.blocks.find((b) => b.type === 'heading');
  const banner = layout === 'banner';
  const fullscreen = layout === 'fullscreen';
  const cardStyle = {
    width: '100%',
    maxWidth: fullscreen ? undefined : layout === 'sheet' || banner ? 560 : layout === 'image' ? 460 : 420,
    backgroundColor: layout === 'image' ? 'transparent' : look.background,
    borderRadius: fullscreen ? 0 : layout === 'sheet' ? undefined : look.radius,
    ...(layout === 'sheet' ? { borderTopLeftRadius: look.radius, borderTopRightRadius: look.radius } : {}),
    padding: layout === 'image' ? 0 : banner ? 14 : 20,
    paddingRight: banner ? 44 : layout === 'image' ? 0 : 20,
    ...(fullscreen ? { flex: 1, justifyContent: 'center' } : {}),
    ...(layout === 'image' ? {} : { shadowColor: '#000', shadowOpacity: 0.25, shadowRadius: 24, elevation: 12 }),
  };
  const card = h(
    View,
    { accessibilityViewIsModal: !banner, accessibilityLabel: heading && heading.type === 'heading' ? heading.text : undefined, style: cardStyle },
    h(
      View,
      {
        onTouchStart: (e: { nativeEvent: { pageX: number } }) => void (swipe.x = e.nativeEvent.pageX),
        onTouchEnd: (e: { nativeEvent: { pageX: number } }) => {
          const dx = e.nativeEvent.pageX - swipe.x;
          if (design.pages.length > 1 && Math.abs(dx) > 50) ui.page(page + (dx < 0 ? 1 : -1));
        },
      },
      ...pages.map((b, i) => h(Block, { key: `${page}-${i}`, block: b, ctx, index: i })),
    ),
    dots,
    close,
  );
  const animation = design.style.animation ?? (layout === 'sheet' || banner ? 'slide' : fullscreen ? 'fade' : 'pop');
  return h(
    Frame,
    { banner, position: design.position, overlay: design.style.overlay ?? 0.45, fullscreen, sheet: layout === 'sheet', dismissOutside: design.style.dismissOnTapOutside !== false && OUTSIDE.includes(layout), onDismiss: () => controller.dismiss(message) },
    h(Entrance, { kind: animation }, card),
  );
};

const PlainCard = ({ message, look, controller }: { message: InAppMessage; look: Look; controller: ReturnType<typeof inAppController> }) => {
  const [open, setOpen] = useState(true);
  if (!open) return null;
  const act = (how: 'clicked' | 'dismissed') => controller.act(message, how, () => setOpen(false));
  const parts = message.parts.map((part) => {
    if (part === 'image' && message.imageUrl) {
      return h(Image, { key: 'image', source: { uri: message.imageUrl }, accessibilityIgnoresInvertColors: true, style: { width: '100%', height: 160, borderRadius: Math.max(0, look.radius - 6), marginBottom: 12 } });
    }
    if (part === 'title') return h(Text, { key: 'title', accessibilityRole: 'header', style: { fontSize: 18, fontWeight: '700', color: look.text, marginBottom: 6 } }, message.title);
    if (part === 'body') return h(Text, { key: 'body', style: { fontSize: 14, lineHeight: 21, color: look.text, opacity: 0.85, marginBottom: 12 } }, message.body);
    if (part === 'button' && message.buttonLabel) {
      return h(
        Pressable,
        { key: 'button', accessibilityRole: 'button', onPress: () => act('clicked'), style: { backgroundColor: look.accent, borderRadius: 10, paddingVertical: 12, alignItems: 'center' } },
        h(Text, { style: { color: '#fff', fontWeight: '600' } }, message.buttonLabel),
      );
    }
    return null;
  });
  const close = h(
    Pressable,
    { key: 'close', accessibilityRole: 'button', accessibilityLabel: 'Close', hitSlop: 12, onPress: () => act('dismissed'), style: { position: 'absolute', top: 8, right: 12 } },
    h(Text, { style: { fontSize: 22, color: look.text, opacity: 0.6 } }, '×'),
  );
  const banner = message.layout === 'banner';
  const card = h(
    View,
    { accessibilityViewIsModal: !banner, style: { width: '100%', maxWidth: 420, backgroundColor: look.background, borderRadius: look.radius, padding: 20, shadowColor: '#000', shadowOpacity: 0.25, shadowRadius: 24, elevation: 12 } },
    ...parts,
    close,
  );
  return h(Frame, { banner, position: message.position, overlay: 0.45, fullscreen: false, sheet: false, dismissOutside: !banner, onDismiss: () => act('dismissed') }, card);
};

/**
 * Draws in-app messages built in the console: cards, banners, sheets, full screens, carousels and image areas with
 * buttons that open your screens. Put it once near the root of your app. A banner floats over your app without
 * blocking touches around it.
 */
export const EngageInApp = ({ engage, style = {}, onOpenUrl, onAction, onCustom, onCopy, onRequestPush }: EngageInAppProps) => {
  const [message, setMessage] = useState<InAppMessage | null>(null);
  const dark = useColorScheme() === 'dark';
  const options: InAppControllerOptions = useMemo(
    () => ({
      ...(onAction ? { onAction } : {}),
      ...(onCopy ? { onCopy } : {}),
      ...(onRequestPush
        ? { onRequestPush }
        : Platform.OS === 'android'
          ? { onRequestPush: () => PermissionsAndroid.request('android.permission.POST_NOTIFICATIONS') }
          : {}),
    }),
    [onAction, onCopy, onRequestPush],
  );
  const controller = useMemo(() => inAppController(engage, onOpenUrl ?? ((url) => void Linking.openURL(url)), options), [engage, onOpenUrl, options]);
  useEffect(() => controller.watch(setMessage), [controller]);
  const handsOff = message?.design?.layout === 'custom' && onCustom !== undefined;
  useEffect(() => {
    if (message && handsOff && onCustom) controller.custom(message, onCustom, setMessage);
  }, [message, handsOff, onCustom, controller]);
  if (!message || handsOff) return null;
  const look = looks(dark, style, message.design);
  if (message.design && message.design.pages.length > 0) {
    return h(DesignCard, { key: message.id, message, design: message.design, look, controller });
  }
  return h(PlainCard, { key: message.id, message, look, controller });
};
