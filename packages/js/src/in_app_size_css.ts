import { resolveSize } from './adapt/size.ts';
import type { FrameSize } from './adapt/size.ts';
import type { InAppDesign } from './in_app_design.ts';

/** The size of this message on this page, or null when it has none. */
export const sizeOnPage = (doc: Document, d: InAppDesign, inline: boolean, host?: HTMLElement): FrameSize | null => {
  const view = doc.defaultView;
  if (!d.size || !view) return null;
  const root = view.getComputedStyle?.(doc.documentElement).fontSize;
  const slot = inline ? (host?.parentElement?.clientWidth ?? 0) : 0;
  return resolveSize(d.size, d.layout, {
    width: slot > 0 ? slot : view.innerWidth,
    height: view.innerHeight,
    textScale: (parseFloat(root ?? '') || 16) / 16,
  });
};

const ALIGN = { top: 'flex-start', center: 'center', bottom: 'flex-end' };

/** Rules laid over a design's own, so the close button stays put and only the content scrolls. */
export const sizedCss = (f: FrameSize, layout: string, inline: boolean): string => {
  const full = layout === 'fullscreen' && !inline;
  const box = full ? '.card .pages' : '.card';
  const rules: string[] = [];
  const size: string[] = [];
  if (f.width !== null) size.push(`width:${f.width}px`, 'max-width:100%');
  if (f.height !== null) size.push(`height:${f.height}px`, 'max-height:100%');
  else if (!inline && !full) size.push(`max-height:${f.maxHeight - f.margin * 2}px`);
  if (size.length) rules.push(`.wrap.wrap ${box}{${size.join(';')}}`);
  if (inline && f.width !== null) rules.push('.wrap.slot{display:flex;justify-content:center}');
  if (!inline && !full) rules.push(`.wrap.wrap{padding:${f.margin}px}`);
  if (!inline && f.position) rules.push(`.wrap.wrap{align-items:${ALIGN[f.position]}}`);
  if (f.radius !== null) rules.push(`.wrap.wrap{--r:${f.radius}px}.wrap.wrap .card{border-radius:${layout === 'sheet' ? `${f.radius}px ${f.radius}px 0 0` : full ? '0' : `${f.radius}px`}}`);
  if (f.padding !== null) rules.push(`.wrap.wrap .card{padding:${f.padding}px}`);
  rules.push('.wrap.wrap .card{display:flex;flex-direction:column;overflow:hidden}.wrap .pages{min-height:0;overflow:auto;flex:0 1 auto}');
  if (full) rules.push('.wrap.wrap .card{align-items:center}.wrap .pages{width:100%}');
  else if (f.height !== null) rules.push('.wrap .pages{flex:1 1 auto}');
  rules.push('.wrap .card>.x,.wrap .head .x{width:44px;height:44px;border-radius:22px;line-height:44px;top:2px;right:auto;inset-inline-end:2px;z-index:1}');
  rules.push('.wrap .card>.pages{padding-top:' + (f.padding !== null && f.padding >= 40 ? 0 : 40 - (f.padding ?? 20)) + 'px}');
  if (f.fit) rules.push(`.wrap .img img{object-fit:${f.fit};height:100%}`);
  if (f.aspect !== null) rules.push(`.wrap .img{aspect-ratio:${f.aspect}}`);
  return '\n' + rules.join('');
};
