import { boxFor, WORD_BLOCKS } from './adapt/element_size.ts';
import type { ElementBox } from './adapt/element_size.ts';
import type { DesignBlock } from './in_app_design.ts';

/** Narrowest each of these draws at its own shape; chosen narrower, it is scaled down. */
const NATURAL: Record<string, number> = { rating: 260, code: 160 };

const MARGINS = { start: ['0', 'auto'], justify: ['0', 'auto'], center: ['auto', 'auto'], end: ['auto', '0'] } as const;

/** The inline rules that hold one block at its chosen size, never wider than the room it is in. */
const rules = (b: DesignBlock, own: ElementBox, banner: boolean, textScale: number): string[] => {
  const out: string[] = [];
  const wide = own.width !== undefined || own.widthPct !== undefined;
  const least = NATURAL[b.type] ?? 0;
  if (own.width !== undefined && own.width < least) out.push(`width:${least}px`, `zoom:${Math.round((own.width / least) * 1000) / 1000}`);
  else if (own.width !== undefined) out.push(`width:min(${own.width}px,100%)`);
  else if (own.widthPct !== undefined) out.push(`width:${own.widthPct}%`, 'min-width:min(24px,100%)');
  if (wide) {
    const [start, end] = MARGINS[b.align ?? (banner ? 'start' : 'center')];
    out.push(`margin-inline-start:${start}`, `margin-inline-end:${end}`);
  }
  if (own.height === undefined) return out;
  const height = WORD_BLOCKS.includes(b.type) ? Math.floor(own.height * Math.min(2, Math.max(1, textScale)) + 0.5) : own.height;
  switch (b.type) {
    case 'heading':
    case 'text':
      out.push(`height:${height}px`, 'overflow:auto', 'display:block');
      break;
    case 'image':
      if (own.width !== undefined) out.push('height:auto', `aspect-ratio:${own.width}/${height}`);
      else out.push(`height:${height}px`, 'aspect-ratio:auto');
      break;
    case 'divider':
      out.push(`border-top-width:${height}px`);
      break;
    case 'spacer':
      out.push(`height:${height}px`);
      break;
    case 'button':
      out.push(`min-height:${height}px`, 'padding-top:2px', 'padding-bottom:2px');
      break;
    default:
      out.push(`min-height:${height}px`);
  }
  return out;
};

/**
 * Sets each block's own size on its node, over whatever it already had, so it can be run again when the window
 * changes. Returns the space asked for above each block.
 */
export const sizeElements = (
  blocks: DesignBlock[],
  nodes: HTMLElement[],
  base: Array<string | null>,
  to: { windowWidth: number; textScale: number; banner: boolean },
): Array<number | undefined> =>
  blocks.map((b, i) => {
    const node = nodes[i]!;
    if (!b.box) return undefined;
    const own = boxFor(b.box, to.windowWidth);
    const set = rules(b, own, to.banner, to.textScale);
    const before = base[i] ?? '';
    const text = [before, ...set].filter(Boolean).join(';');
    if (text) node.setAttribute('style', text);
    else node.removeAttribute('style');
    if (own.height !== undefined) node.setAttribute('data-tall', '');
    else node.removeAttribute('data-tall');
    if (b.type === 'image') {
      const img = node.querySelector('img');
      const fill = [own.height !== undefined ? 'height:100%' : '', own.fit ? `object-fit:${own.fit}` : ''].filter(Boolean).join(';');
      if (fill) img?.setAttribute('style', fill);
      else img?.removeAttribute('style');
    }
    return own.gap;
  });
