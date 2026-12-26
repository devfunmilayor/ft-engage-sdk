import type { DesignBlock, InAppDesign } from '../in_app_design.ts';
import type { EngageFrame, EngageLookEnv, EngagePageLook } from './types.ts';

const DIALOG = { compact: 420, medium: 480, expanded: 560 } as const;
const BANNER = { compact: Number.POSITIVE_INFINITY, medium: 560, expanded: 420 } as const;

export const resolveFrame = (design: InAppDesign, env: EngageLookEnv): EngageFrame => {
  const window = env.width < 600 ? 'compact' : env.width < 840 ? 'medium' : 'expanded';
  const short = env.height < 480;
  const { layout } = design;
  const fit = (max: number) => Math.min(env.width - 32, max);
  const expanded = window === 'expanded';

  let presentation: EngageFrame['presentation'] = 'dialog';
  let width = fit(DIALOG[window]);
  let place: EngageFrame['place'] = design.position;
  if (layout === 'sheet') {
    presentation = expanded ? 'dialog' : 'sheet';
    width = expanded ? fit(560) : window === 'compact' ? env.width : Math.min(env.width, 560);
    place = expanded ? 'center' : 'bottom';
  } else if (layout === 'fullscreen') {
    presentation = expanded ? 'dialog' : 'full';
    width = expanded ? fit(720) : env.width;
    place = 'center';
  } else if (layout === 'banner') {
    presentation = 'banner';
    width = fit(BANNER[window]);
    const bottom = !short && design.position === 'bottom';
    place = expanded ? (bottom ? 'bottomEnd' : 'topEnd') : bottom ? 'bottom' : 'top';
  }
  return {
    window,
    short,
    presentation,
    width,
    place,
    imageBeside: short && (layout === 'modal' || layout === 'carousel' || layout === 'fullscreen'),
    maxLines: short && layout === 'banner' ? 2 : null,
    stackButtons: (env.textScale ?? 1) >= 1.3,
  };
};

const rows = (blocks: DesignBlock[], frame: EngageFrame): EngagePageLook['rows'] => {
  const groups: number[][] = [];
  blocks.forEach((block, i) => {
    const last = groups[groups.length - 1];
    if (last && block.row !== undefined && blocks[i - 1]!.row === block.row && last.length < 3) last.push(i);
    else groups.push([i]);
  });
  return groups.map((g) => ({
    blocks: g,
    stacked: g.length > 1 && frame.stackButtons && (frame.window === 'compact' || g.some((i) => blocks[i]!.type === 'button')),
  }));
};

export const resolvePages = (design: InAppDesign, frame: EngageFrame): EngagePageLook[] =>
  design.pages.map((page) => ({ rows: rows(page.blocks, frame), aligns: page.blocks.map((b) => b.align ?? null) }));
