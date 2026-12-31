import { boxFor, WORD_BLOCKS } from '@ft-engage/sdk';
import type { DesignBlock, ElementBox } from '@ft-engage/sdk';

export interface Sized {
  own: ElementBox;
  /** The height asked for, grown with the person's text where the block holds words. */
  height: number | undefined;
  /** Style of the view around the block: its width, place and the space above it. */
  wrap: Record<string, unknown>;
}

const PLACE = { start: 'flex-start', justify: 'flex-start', center: 'center', end: 'flex-end' } as const;

/** What one block was asked to be on this screen, or null to draw it as before. */
export const sizedBlock = (block: DesignBlock, screen: { width: number; fontScale?: number }, banner: boolean): Sized | null => {
  if (!block.box) return null;
  const own = boxFor(block.box, screen.width);
  if (Object.keys(own).length === 0) return null;
  const grow = WORD_BLOCKS.includes(block.type) ? Math.min(2, Math.max(1, screen.fontScale ?? 1)) : 1;
  const height = own.height === undefined ? undefined : Math.floor(own.height * grow + 0.5);
  const wide = own.width !== undefined || own.widthPct !== undefined;
  return {
    own,
    height,
    wrap: {
      ...(wide ? { width: own.width ?? `${own.widthPct}%`, maxWidth: '100%', alignSelf: PLACE[block.align ?? (banner ? 'start' : 'center')] } : {}),
      ...(own.gap === undefined ? {} : { marginTop: own.gap }),
    },
  };
};
