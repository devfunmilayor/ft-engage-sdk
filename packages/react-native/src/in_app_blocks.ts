import { createElement as h, useEffect, useState } from 'react';
import { Image, Pressable, ScrollView, Text, useWindowDimensions, View } from 'react-native';
import { countdownText } from '@ft-engage/sdk';
import type { DesignBlock, EngageAction } from '@ft-engage/sdk';
import { sizedBlock } from './in_app_element.ts';
import type { Sized } from './in_app_element.ts';
import { fontStyle } from './in_app_font.ts';
import type { EngageFonts } from './in_app_font.ts';

/** What an adaptive design adds to a block's look. Saved designs have none of it and draw as before. */
export interface AdaptiveStyle {
  /** The app's body size against 14. */
  scale: number;
  family: string | null;
  heading: string | null;
  muted: string;
  accentText: string;
  buttonRadius: number;
  buttonHeight: number;
  primaryBorder: string | null;
  textAlign: 'auto' | 'left' | 'center' | 'right' | 'justify';
  /** Where a button sits when it does not take the full width, or null for full width. */
  self: 'flex-start' | 'center' | 'flex-end' | null;
  row: 'flex-start' | 'center' | 'flex-end';
  /** Lines of text before "More", on a short screen. */
  lines: number | null;
}

/** Text props and style of an adaptive block: the app's font and sizes, growing with the person's text up to twice. */
const type = (look: Look, size: number, family: string | null, lineHeight?: number) => {
  const a = look.adaptive!;
  return { fontSize: size * a.scale, ...(lineHeight ? { lineHeight: lineHeight * a.scale } : {}), ...(family ? { fontFamily: family } : {}), textAlign: a.textAlign };
};
const grow = (look: Look) => (look.adaptive ? { maxFontSizeMultiplier: 2 } : {});

export interface Look {
  adaptive?: AdaptiveStyle;
  accent: string;
  background: string;
  text: string;
  buttonText: string;
  radius: number;
  line: string;
  fonts?: EngageFonts | undefined;
  /** How a sized message shows its pictures. */
  imageFit?: 'cover' | 'contain' | null | undefined;
  imageAspect?: number | null | undefined;
  /** A banner holds sized blocks at its start, not its middle. */
  banner?: boolean | undefined;
}

export interface BlockContext {
  look: Look;
  /** Presses a button or image area. */
  press(actions: EngageAction[], label: string): void;
  rate(event: string, value: number): void;
  copy(text: string): void | Promise<unknown>;
}

const ASPECT = { wide: 16 / 9, square: 1, tall: 3 / 4 } as const;
const FACES = ['😠', '🙁', '😐', '🙂', '😍'];

const Img = ({ block, ctx, sized }: { block: Extract<DesignBlock, { type: 'image' }>; ctx: BlockContext; sized?: Sized | null }) => {
  const [broken, setBroken] = useState(false);
  if (broken) return null;
  const fit = block.aspect === 'fit';
  const ratio = block.aspect === 'fit' ? 1 : ASPECT[block.aspect];
  const shape = ctx.look.imageAspect ? { aspectRatio: ctx.look.imageAspect } : fit ? { height: 180 } : { aspectRatio: ratio };
  // A width and height in points keep that shape where the screen is narrower; otherwise the height is exact.
  const chosen = sized?.height === undefined ? shape : sized.own.width === undefined ? { height: sized.height } : { aspectRatio: sized.own.width / sized.height };
  return h(
    View,
    { style: { width: '100%', ...chosen, borderRadius: Math.max(0, ctx.look.radius - 6), overflow: 'hidden', backgroundColor: ctx.look.line, marginBottom: ctx.look.adaptive ? 0 : 12 } },
    h(Image, { source: { uri: block.url }, accessibilityLabel: block.alt || undefined, accessibilityIgnoresInvertColors: true, resizeMode: sized?.own.fit ?? ctx.look.imageFit ?? (fit ? 'contain' : 'cover'), onError: () => setBroken(true), style: { width: '100%', height: '100%' } }),
    ...block.hotspots.map((s, i) =>
      h(Pressable, {
        key: `hot${i}`,
        accessibilityRole: 'button',
        accessibilityLabel: s.label || 'Open',
        onPress: () => ctx.press(s.actions, s.label),
        style: { position: 'absolute', left: `${s.x * 100}%`, top: `${s.y * 100}%`, width: `${s.w * 100}%`, height: `${s.h * 100}%` },
      }),
    ),
  );
};

const Rating = ({ block, ctx }: { block: Extract<DesignBlock, { type: 'rating' }>; ctx: BlockContext }) => {
  const [value, setValue] = useState(0);
  const emoji = block.kind === 'emoji';
  const row = h(
    View,
    { accessibilityRole: 'radiogroup', accessibilityLabel: block.label || 'Rating', style: { flexDirection: 'row', justifyContent: ctx.look.adaptive?.row ?? 'center', marginBottom: ctx.look.adaptive ? 0 : 12 } },
    ...[1, 2, 3, 4, 5].map((n) => {
      const on = emoji ? value === n : n <= value;
      return h(
        Pressable,
        {
          key: `r${n}`,
          accessibilityRole: 'radio',
          accessibilityLabel: `${n} of 5`,
          accessibilityState: { selected: value === n },
          hitSlop: 6,
          onPress: () => {
            setValue(n);
            ctx.rate(block.event, n);
          },
          style: { padding: 4 },
        },
        h(Text, { style: { fontSize: 28, color: on ? '#f5b301' : ctx.look.line, opacity: emoji && value !== 0 && !on ? 0.45 : 1 } }, emoji ? FACES[n - 1] : '★'),
      );
    }),
  );
  const a = ctx.look.adaptive;
  const label = { fontSize: 13, opacity: 0.7, textAlign: 'center', color: ctx.look.text, marginBottom: 4, ...(a ? { ...type(ctx.look, 13, a.family), opacity: 1, color: a.muted } : {}) };
  return block.label ? h(View, null, h(Text, { ...grow(ctx.look), style: { ...label, ...fontStyle(block.font, 13, ctx.look.fonts) } }, block.label), row) : row;
};

const Countdown = ({ block, ctx }: { block: Extract<DesignBlock, { type: 'countdown' }>; ctx: BlockContext }) => {
  const [now, setNow] = useState(Date.now());
  useEffect(() => {
    const id = setInterval(() => setNow(Date.now()), 1000);
    return () => clearInterval(id);
  }, []);
  return h(
    View,
    { accessible: true, accessibilityRole: 'timer', style: { alignItems: ctx.look.adaptive?.row ?? 'center', marginBottom: ctx.look.adaptive ? 0 : 12 } },
    block.label ? h(Text, { ...grow(ctx.look), style: { fontSize: 13, opacity: 0.7, color: ctx.look.text, ...(ctx.look.adaptive ? { ...type(ctx.look, 13, ctx.look.adaptive.family), opacity: 1, color: ctx.look.adaptive.muted } : {}), ...fontStyle(block.font, 13, ctx.look.fonts) } }, block.label) : null,
    h(Text, { ...grow(ctx.look), style: { fontSize: 26, fontWeight: '700', color: ctx.look.text, ...(ctx.look.adaptive ? type(ctx.look, 26, ctx.look.adaptive.family) : {}), ...fontStyle(block.font, 26, ctx.look.fonts) } }, countdownText(block.until - now)),
  );
};

const Code = ({ block, ctx }: { block: Extract<DesignBlock, { type: 'code' }>; ctx: BlockContext }) => {
  const [copied, setCopied] = useState(false);
  return h(
    View,
    { style: { marginBottom: ctx.look.adaptive ? 0 : 12 } },
    block.label ? h(Text, { style: { fontSize: 13, opacity: 0.7, textAlign: 'center', color: ctx.look.text, marginBottom: 4 } }, block.label) : null,
    h(
      View,
      { style: { flexDirection: 'row', alignItems: 'center', borderWidth: 1.5, borderStyle: 'dashed', borderColor: ctx.look.line, borderRadius: 10, paddingVertical: 8, paddingHorizontal: 10 } },
      h(Text, { selectable: true, style: { flex: 1, fontSize: 16, fontWeight: '700', letterSpacing: 1, color: ctx.look.text, ...fontStyle(block.font, 16, ctx.look.fonts) } }, block.code),
      h(
        Pressable,
        {
          accessibilityRole: 'button',
          accessibilityLabel: `Copy code ${block.code}`,
          onPress: () => {
            void Promise.resolve(ctx.copy(block.code)).then(() => {
              setCopied(true);
              setTimeout(() => setCopied(false), 1500);
            });
          },
          style: { backgroundColor: ctx.look.accent, borderRadius: 8, paddingVertical: 6, paddingHorizontal: 10, ...(ctx.look.adaptive ? { minHeight: 44, minWidth: 44, justifyContent: 'center', borderRadius: ctx.look.adaptive.buttonRadius } : {}) },
        },
        h(Text, { style: { color: ctx.look.buttonText, fontSize: 13 } }, copied ? 'Copied' : 'Copy'),
      ),
    ),
  );
};

/** A button fills the width chosen for it and is at least the height chosen. */
const pressed = (sized: Sized | null) => ({
  ...(sized?.own.width !== undefined || sized?.own.widthPct !== undefined ? { alignSelf: 'stretch' } : {}),
  ...(sized?.height === undefined ? {} : { minHeight: sized.height, paddingVertical: 2, justifyContent: 'center' }),
});

/** Body or heading text of an adaptive design, cut with "More" where the screen is short. */
const AdaptiveText = ({ text, header, look, font }: { text: string; header: boolean; look: Look; font?: DesignBlock['font'] }) => {
  const [all, setAll] = useState(false);
  const a = look.adaptive!;
  // Roughly two lines of a phone's width; React Native cannot say beforehand whether text fits.
  const cut = a.lines !== null && !all && text.length > a.lines * 36;
  const node = h(
    Text,
    {
      ...grow(look),
      ...(header ? { accessibilityRole: 'header' } : {}),
      ...(cut ? { numberOfLines: a.lines } : {}),
      style: header
        ? { fontWeight: '700', color: look.text, ...type(look, 20, a.heading, 25), ...fontStyle(font, 20, look.fonts) }
        : { color: a.muted, ...type(look, 14, a.family, 21), ...fontStyle(font, 14, look.fonts) },
    },
    text,
  );
  if (!cut) return node;
  return h(
    View,
    null,
    node,
    h(Pressable, { accessibilityRole: 'button', onPress: () => setAll(true), style: { minHeight: 44, justifyContent: 'center', alignSelf: 'flex-start' } }, h(Text, { style: { color: a.accentText, fontWeight: '600' } }, 'More')),
  );
};

/**
 * One block of a design at the size chosen for it. `flush` drops the space under it, because the block below chose
 * its own space above.
 */
export const Block = ({ block, ctx, index, flush }: { block: DesignBlock; ctx: BlockContext; index: number; flush?: boolean }) => {
  const screen = useWindowDimensions();
  const sized = sizedBlock(block, screen, ctx.look.banner === true);
  const drawn = draw(block, ctx, index, sized, flush === true);
  if (!sized) return drawn;
  const tall = sized.height;
  if (tall !== undefined && (block.type === 'heading' || block.type === 'text')) {
    return h(View, { style: sized.wrap }, h(ScrollView, { nestedScrollEnabled: true, style: { height: tall, flexGrow: 0 } }, drawn));
  }
  const least = tall !== undefined && (block.type === 'rating' || block.type === 'countdown' || block.type === 'code') ? { minHeight: tall } : {};
  return h(View, { style: { ...sized.wrap, ...least } }, drawn);
};

/** The block itself, drawn with React Native components. */
const draw = (block: DesignBlock, ctx: BlockContext, index: number, sized: Sized | null, flush: boolean) => {
  const { look } = ctx;
  const tall = sized?.height;
  const under = flush ? { marginBottom: 0 } : {};
  switch (block.type) {
    case 'heading':
      if (look.adaptive) return h(AdaptiveText, { key: index, text: block.text, header: true, look, font: block.font });
      return h(Text, { key: index, accessibilityRole: 'header', style: { fontSize: 20, fontWeight: '700', color: look.text, marginBottom: 8, ...fontStyle(block.font, 20, look.fonts), ...under } }, block.text);
    case 'text':
      if (look.adaptive) return h(AdaptiveText, { key: index, text: block.text, header: false, look, font: block.font });
      return h(Text, { key: index, style: { fontSize: 14, lineHeight: 21, color: look.text, opacity: 0.85, marginBottom: 12, ...fontStyle(block.font, 14, look.fonts), ...under } }, block.text);
    case 'divider':
      return h(View, { key: index, style: { height: tall ?? 1, backgroundColor: look.line, marginVertical: look.adaptive ? 0 : 12, ...under } });
    case 'spacer':
      return h(View, { key: index, style: { height: tall ?? block.size } });
    case 'image':
      return h(Img, { key: index, block, ctx, sized });
    case 'rating':
      return h(Rating, { key: index, block, ctx });
    case 'countdown':
      return h(Countdown, { key: index, block, ctx });
    case 'code':
      return h(Code, { key: index, block, ctx });
    case 'button': {
      const primary = block.style === 'primary';
      const outline = block.style === 'secondary';
      const a = look.adaptive;
      if (a) {
        return h(
          Pressable,
          {
            key: index,
            accessibilityRole: 'button',
            onPress: () => ctx.press(block.actions, block.label),
            style: {
              backgroundColor: primary ? look.accent : 'transparent',
              borderWidth: outline ? 1.5 : primary && a.primaryBorder ? 1 : 0,
              borderColor: outline ? a.accentText : (a.primaryBorder ?? a.accentText),
              borderRadius: a.buttonRadius,
              minHeight: a.buttonHeight,
              paddingVertical: 8,
              paddingHorizontal: 16,
              alignItems: 'center',
              justifyContent: 'center',
              ...(a.self ? { alignSelf: a.self } : {}),
              ...pressed(sized),
            },
          },
          h(Text, { ...grow(look), style: { fontWeight: '600', color: primary ? look.buttonText : a.accentText, ...type(look, 14, a.family), ...fontStyle(block.font, 14, look.fonts), textAlign: 'center' } }, block.label),
        );
      }
      return h(
        Pressable,
        {
          key: index,
          accessibilityRole: 'button',
          onPress: () => ctx.press(block.actions, block.label),
          style: { backgroundColor: primary ? look.accent : 'transparent', borderWidth: outline ? 1.5 : 0, borderColor: look.accent, borderRadius: 10, paddingVertical: 12, alignItems: 'center', marginBottom: 8, ...under, ...pressed(sized) },
        },
        h(Text, { style: { fontWeight: '600', color: primary ? look.buttonText : outline ? look.accent : look.text, ...fontStyle(block.font, 14, look.fonts) } }, block.label),
      );
    }
  }
};
