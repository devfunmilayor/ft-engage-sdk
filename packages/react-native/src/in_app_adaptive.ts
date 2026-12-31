// An adaptive design (`adapt: 1`) drawn from its resolved look. Saved designs without it never come here.
import { createElement as h, useState } from 'react';
import { I18nManager, Modal, Platform, Pressable, ScrollView, StyleSheet, Text, useWindowDimensions, View } from 'react-native';
import type { DesignBlock, EngageLook, InAppDesign, InAppMessage } from '@ft-engage/sdk';
import { Block } from './in_app_blocks.ts';
import { sizedBlock } from './in_app_element.ts';
import { sizeOnScreen, sizedBody, sizedStyle } from './in_app_sized.ts';
import type { AdaptiveStyle, BlockContext, Look } from './in_app_blocks.ts';
import type { inAppController } from './in_app_controller.ts';
import type { EngageFonts } from './in_app_font.ts';

/** The safe areas of the screen, for example from `useSafeAreaInsets()` of `react-native-safe-area-context`. */
export interface EngageInsets {
  top: number;
  bottom: number;
  left: number;
  right: number;
}

/** What taps do, for a card over the app or in a slot. */
export interface CardActions {
  press(actions: Parameters<ReturnType<typeof inAppController>['press']>[1], label: string, page: (n: number) => void): void;
  copy(text: string, page: (n: number) => void): void | Promise<unknown>;
  rate(event: string, value: number): void;
  dismiss(): void;
}

const factor = (look: EngageLook) => look.font.baseSize / 14;

/** Whether a row's buttons would not fit side by side. React Native cannot measure text first, so this estimates. */
export const rowStacks = (blocks: DesignBlock[], row: { blocks: number[]; stacked: boolean }, look: EngageLook, width: number): boolean => {
  const each = (width - look.space * 1.25 * (row.blocks.length - 1)) / row.blocks.length;
  return row.stacked || row.blocks.some((i) => {
    const b = blocks[i]!;
    return b.type === 'button' && b.label.length * 14 * factor(look) * Math.min(look.textScale, 2) * 0.56 > each - 32;
  });
};

const blockLook = (design: InAppDesign, look: EngageLook, block: DesignBlock): Look => {
  const c = look.colors;
  const banner = design.layout === 'banner';
  const align = block.align ?? (banner ? 'start' : 'center');
  const mirrored = I18nManager.isRTL;
  const adaptive: AdaptiveStyle = {
    scale: factor(look),
    family: look.font.family,
    heading: look.font.heading,
    muted: c.muted,
    accentText: c.accentText,
    buttonRadius: look.shape.button,
    buttonHeight: Math.max(Platform.OS === 'android' ? 48 : 44, look.shape.buttonHeight),
    primaryBorder: look.primaryOutline ? c.onSurface : null,
    // React Native swaps left and right itself on a right-to-left app.
    textAlign: align === 'start' ? (mirrored ? 'auto' : 'left') : align === 'end' ? 'right' : align,
    self: banner || block.align ? (align === 'start' ? 'flex-start' : align === 'end' ? 'flex-end' : 'center') : null,
    row: align === 'start' ? 'flex-start' : align === 'end' ? 'flex-end' : 'center',
    lines: look.frame.maxLines,
  };
  return { accent: c.primary, background: c.surface, text: c.onSurface, buttonText: c.onPrimary, radius: look.shape.card, line: c.outline, adaptive, banner };
};

export const AdaptiveCard = ({
  message,
  design,
  look,
  actions,
  insets,
  inline,
  fonts,
}: {
  message: InAppMessage;
  design: InAppDesign;
  look: EngageLook;
  actions: CardActions;
  insets?: EngageInsets | undefined;
  inline?: boolean | undefined;
  fonts?: EngageFonts | undefined;
}) => {
  const [page, setPage] = useState(0);
  const [touch] = useState(() => ({ x: 0 }));
  const last = design.pages.length - 1;
  const goto = (n: number) => setPage(Math.max(0, Math.min(last, n)));
  const { frame, colors: c } = look;
  const gap = look.space * 1.25;
  const banner = design.layout === 'banner';
  const side = look.space * (banner ? 1.5 : 2.5);
  const presentation = inline ? 'inline' : frame.presentation;
  const radius = banner ? Math.min(20, look.shape.card) : look.shape.card;
  const safe = insets ?? (Platform.OS === 'ios' ? { top: 47, bottom: 34, left: 0, right: 0 } : { top: 24, bottom: 0, left: 0, right: 0 });
  const screen = useWindowDimensions();
  const sized = sizeOnScreen(design, inline ? { ...screen, width: screen.width - 32 } : screen, inline ? { top: 0, bottom: 0, left: 0, right: 0 } : safe);
  const width = sized?.width ?? frame.width;
  const blocks = design.pages[page]?.blocks ?? [];

  const context = (b: DesignBlock): BlockContext => ({
    look: { ...blockLook(design, look, b), fonts, imageFit: sized?.fit, imageAspect: sized?.aspect },
    press: (a, label) => actions.press(a, label, goto),
    rate: (event, value) => actions.rate(event, value),
    copy: (text) => actions.copy(text, goto),
  });
  const draw = (i: number) => h(Block, { key: `${page}-${i}`, block: blocks[i]!, ctx: context(blocks[i]!), index: i });
  const spaced = (i: number) => blocks[i]?.type === 'spacer';

  const picture = frame.imageBeside && !inline ? blocks.findIndex((b) => b.type === 'image') : -1;
  const rows = (look.pages[page]?.rows ?? []).map((r) => ({ ...r, blocks: r.blocks.filter((i) => i !== picture) })).filter((r) => r.blocks.length > 0);
  const drawn = rows.map((r, n) => {
    const asked = sizedBlock(blocks[r.blocks[0]!]!, screen, banner)?.own.gap;
    const top = asked !== undefined ? 0 : n > 0 && !spaced(r.blocks[0]!) && !spaced(rows[n - 1]!.blocks.at(-1)!) ? gap : 0;
    if (r.blocks.length === 1) return h(View, { key: `${page}-r${n}`, style: { marginTop: top } }, draw(r.blocks[0]!));
    const stacked = rowStacks(blocks, r, look, width - side * 2);
    return h(
      View,
      { key: `${page}-r${n}`, style: { marginTop: top, flexDirection: stacked ? 'column' : 'row', gap } },
      ...r.blocks.map((i) => h(View, { key: `c${i}`, style: stacked ? {} : { flex: 1 } }, draw(i))),
    );
  });
  const column = h(View, { key: 'column' }, ...drawn);
  const body =
    picture < 0
      ? column
      : rows.length === 0
        ? draw(picture)
        : h(View, { style: { flexDirection: 'row', gap } }, h(View, { style: { flex: 1 } }, draw(picture)), h(View, { style: { flex: 1 } }, column));

  const close =
    design.style.closeButton === false
      ? h(View, { key: 'head', style: { height: 8 } })
      : h(
          View,
          { key: 'head', style: { alignItems: 'flex-end' } },
          h(
            Pressable,
            {
              accessibilityRole: 'button',
              accessibilityLabel: 'Close',
              onPress: () => actions.dismiss(),
              style: { width: Platform.OS === 'android' ? 48 : 44, height: Platform.OS === 'android' ? 48 : 44, alignItems: 'center', justifyContent: 'center', marginEnd: -Math.min(side, 12) },
            },
            h(Text, { maxFontSizeMultiplier: 1.3, style: { fontSize: 22, color: c.muted } }, '×'),
          ),
        );
  const dots =
    design.layout === 'carousel' && design.pages.length > 1
      ? h(
          View,
          { key: 'dots', style: { flexDirection: 'row', justifyContent: 'center', marginTop: gap } },
          ...design.pages.map((_p, i) =>
            h(Pressable, { key: `d${i}`, accessibilityRole: 'button', accessibilityLabel: `Page ${i + 1} of ${design.pages.length}`, accessibilityState: { selected: i === page }, hitSlop: 8, onPress: () => goto(i), style: { width: i === page ? 20 : 8, height: 8, borderRadius: 4, marginHorizontal: 3, backgroundColor: i === page ? c.accentText : c.outline } }),
          ),
        )
      : null;
  const content = h(
    View,
    {
      key: 'pages',
      onTouchStart: (e: { nativeEvent: { pageX: number } }) => void (touch.x = e.nativeEvent.pageX),
      onTouchEnd: (e: { nativeEvent: { pageX: number } }) => {
        const dx = e.nativeEvent.pageX - touch.x;
        if (design.pages.length > 1 && Math.abs(dx) > 50) goto(page + (dx < 0 ? 1 : -1) * (look.dir === 'rtl' ? -1 : 1));
      },
    },
    body,
  );
  const full = presentation === 'full';
  const sheet = presentation === 'sheet';
  const heading = design.pages[0]?.blocks.find((b) => b.type === 'heading');
  const card = h(
    View,
    {
      accessibilityViewIsModal: !banner && !inline,
      accessibilityLabel: heading && heading.type === 'heading' ? heading.text : undefined,
      style: {
        width: inline || full ? '100%' : width,
        maxWidth: '100%',
        ...(full ? { flex: 1, justifyContent: 'center' } : inline ? {} : { maxHeight: frame.short ? '100%' : '90%' }),
        backgroundColor: c.surface,
        ...(full ? {} : sheet ? { borderTopLeftRadius: radius, borderTopRightRadius: radius } : { borderRadius: radius }),
        paddingHorizontal: side,
        paddingTop: full ? safe.top : 4,
        paddingBottom: side + (full || sheet ? safe.bottom : 0),
        ...(inline ? { borderWidth: 1, borderColor: c.outline } : full ? {} : { shadowColor: '#000', shadowOpacity: 0.25, shadowRadius: 24, elevation: 12 }),
        ...(sized ? sizedStyle(sized, design.layout) : {}),
      },
    },
    close,
    sized ? sizedBody(sized, design.layout, content) : inline ? content : h(ScrollView, { key: 'scroll', style: { flexGrow: 0, flexShrink: 1 } }, content),
    dots,
  );

  if (inline) return sized ? h(View, { style: { alignItems: 'center' } }, card) : card;
  const place = sized?.position ?? frame.place;
  const gutter = (inset: number) => (sized ? Math.max(sized.margin, inset) : Math.max(16, inset));
  if (presentation === 'banner') {
    const bottom = place === 'bottom' || place === 'bottomEnd';
    const end = frame.place === 'topEnd' || frame.place === 'bottomEnd';
    return h(
      View,
      {
        pointerEvents: 'box-none',
        style: { ...StyleSheet.absoluteFillObject, justifyContent: bottom ? 'flex-end' : 'flex-start', alignItems: end ? 'flex-end' : 'center', paddingTop: gutter(safe.top), paddingBottom: gutter(safe.bottom), paddingLeft: gutter(safe.left), paddingRight: gutter(safe.right) },
      },
      card,
    );
  }
  const overlay = full ? 'transparent' : `rgba(0,0,0,${design.style.overlay ?? 0.45})`;
  return h(
    Modal,
    { transparent: true, visible: true, animationType: look.motion === 'none' ? 'none' : look.motion === 'slide' ? 'slide' : 'fade', onRequestClose: () => actions.dismiss() },
    h(
      Pressable,
      {
        key: `back-${message.id}`,
        accessible: false,
        onPress: !full && design.style.dismissOnTapOutside !== false ? () => actions.dismiss() : undefined,
        style: {
          flex: 1,
          backgroundColor: overlay,
          alignItems: 'center',
          justifyContent: sheet || place === 'bottom' ? 'flex-end' : place === 'top' ? 'flex-start' : 'center',
          ...(full || sheet ? {} : { padding: sized ? sized.margin : 16, paddingTop: gutter(safe.top), paddingBottom: gutter(safe.bottom) }),
        },
      },
      h(Pressable, { accessible: false, onPress: () => undefined, style: { width: '100%', alignItems: 'center', ...(full ? { flex: 1 } : { maxHeight: '100%' }) } }, card),
    ),
  );
};
