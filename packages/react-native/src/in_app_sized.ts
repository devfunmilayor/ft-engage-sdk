import { createElement as h } from 'react';
import { ScrollView } from 'react-native';
import { resolveSize } from '@ft-engage/sdk';
import type { FrameSize, InAppDesign } from '@ft-engage/sdk';

export interface SafeInsets {
  top: number;
  bottom: number;
  left: number;
  right: number;
}

/** The size the console chose for this screen, or null when the message has none. */
export const sizeOnScreen = (design: InAppDesign | null | undefined, window: { width: number; height: number; fontScale?: number }, safe: SafeInsets): FrameSize | null =>
  design?.size
    ? resolveSize(design.size, design.layout, {
        width: window.width,
        height: window.height,
        safeTop: safe.top,
        safeBottom: safe.bottom,
        safeLeft: safe.left,
        safeRight: safe.right,
        textScale: window.fontScale ?? 1,
      })
    : null;

/** Card rules for a chosen size; only what was chosen is overridden. */
export const sizedStyle = (f: FrameSize, layout: string): Record<string, unknown> => {
  const full = layout === 'fullscreen';
  const out: Record<string, unknown> = {};
  if (!full) {
    if (f.width !== null) Object.assign(out, { width: f.width, maxWidth: '100%' });
    if (f.height !== null) Object.assign(out, { height: f.height, maxHeight: '100%' });
    else out.maxHeight = f.maxHeight - f.margin * 2;
    if (f.radius !== null) {
      if (layout === 'sheet') Object.assign(out, { borderTopLeftRadius: f.radius, borderTopRightRadius: f.radius });
      else out.borderRadius = f.radius;
    }
  }
  if (f.padding !== null) Object.assign(out, { paddingHorizontal: f.padding, paddingBottom: f.padding, paddingLeft: f.padding, paddingRight: f.padding });
  return out;
};

/** Content that scrolls inside a sized card, so the close button and dots stay put. */
export const sizedBody = (f: FrameSize, layout: string, content: unknown) => {
  const full = layout === 'fullscreen';
  return h(
    ScrollView,
    {
      key: 'scroll',
      style: {
        flexGrow: f.height !== null && !full ? 1 : 0,
        flexShrink: 1,
        ...(full ? { width: f.width ?? '100%', maxWidth: '100%', alignSelf: 'center', ...(f.height !== null ? { maxHeight: f.height } : {}) } : {}),
      },
    },
    content as never,
  );
};
