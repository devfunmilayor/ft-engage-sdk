// The styles of an adaptive design, from its resolved look. Saved designs without `adapt` never use these.
import type { EngageLook } from './adapt/types.ts';
import type { InAppDesign } from './in_app_design.ts';

const FONT = 'system-ui,-apple-system,Segoe UI,Roboto,sans-serif';

export const adaptiveCss = (d: InAppDesign, look: EngageLook, inline: boolean): string => {
  const c = look.colors;
  const { frame } = look;
  const banner = d.layout === 'banner';
  const factor = (look.font.baseSize / 14) * look.textScale;
  const px = (v: number) => `${Math.round(v * factor * 10) / 10}px`;
  const family = (name: string | null) => (name ? `${name},${FONT}` : FONT);
  const gap = look.space * 1.25;
  const side = look.space * (banner ? 1.5 : 2.5);
  const radius = banner ? Math.min(20, look.shape.card) : look.shape.card;
  const safe = (edge: string, min: number) => `max(${min}px,env(safe-area-inset-${edge}))`;
  return `:host{all:initial${inline ? ';display:block' : ''}}*{box-sizing:border-box}[hidden]{display:none!important}
.wrap{position:fixed;inset:0;display:flex;justify-content:center;pointer-events:none;z-index:2147483000;padding:${safe('top', 16)} ${safe('right', 16)} ${safe('bottom', 16)} ${safe('left', 16)};font-family:${family(look.font.family)};-webkit-text-size-adjust:100%}
.top,.topEnd{align-items:flex-start}.center{align-items:center}.bottom,.bottomEnd{align-items:flex-end}.topEnd,.bottomEnd{justify-content:flex-end}
.wrap.p-sheet,.wrap.p-full{padding:0}.wrap.p-dialog,.wrap.p-sheet{pointer-events:auto;background:rgba(0,0,0,${d.style.overlay ?? 0.45})}
.card{pointer-events:auto;position:relative;display:flex;flex-direction:column;width:${frame.width}px;max-width:100%;max-height:${frame.short ? '100%' : '90%'};background:${c.surface};color:${c.onSurface};border-radius:${radius}px;box-shadow:0 18px 50px rgba(0,0,0,.28);padding:4px ${side}px ${side}px}
.p-full .card{width:100%;height:100%;max-height:none;border-radius:0;box-shadow:none;padding-top:${safe('top', 4)};padding-bottom:${safe('bottom', side)}}
.p-sheet .card{border-radius:${radius}px ${radius}px 0 0;padding-bottom:${safe('bottom', side)}}
.wrap.slot{position:static;display:block;padding:0;z-index:auto;background:none;pointer-events:auto}.slot .card{width:100%;max-height:none;box-shadow:none;border:1px solid ${c.outline}}
.pages{overflow:auto;min-height:0}
.head{display:flex;justify-content:flex-end;flex:none;min-height:8px}
.x{width:44px;height:44px;margin-inline-end:-${Math.min(side, 12)}px;border:0;border-radius:22px;background:none;color:${c.muted};font-size:22px;line-height:44px;cursor:pointer}
@keyframes pop{from{opacity:0;transform:scale(.96)}to{opacity:1;transform:none}}@keyframes fade{from{opacity:0}to{opacity:1}}@keyframes slide{from{opacity:0;transform:translateY(24px)}to{opacity:1;transform:none}}
.a-pop{animation:pop .2s ease-out}.a-fade{animation:fade .2s ease-out}.a-slide{animation:slide .24s ease-out}
@media(prefers-reduced-motion:reduce){.card{animation:none}}
.b{min-width:0}.b+.b{margin-top:${gap}px}.b.sp+.b,.b+.b.sp{margin-top:0}
.al-start{text-align:start}.al-center{text-align:center}.al-end{text-align:end}.al-justify{text-align:justify}
.row{display:flex;flex-wrap:wrap;gap:${gap}px}.row>.b{flex:1 1 0;margin:0}.row>.b.btnb{min-width:max-content}.row .btn{white-space:nowrap}
.row.stacked{flex-direction:column;flex-wrap:nowrap}.row.stacked>.b{flex:none;min-width:0}.row.stacked .btn{white-space:normal}
.beside{display:flex;gap:${gap}px;align-items:flex-start}.beside>*{flex:1;min-width:0}
h2{margin:0;font-family:${family(look.font.heading)};font-size:${px(20)};line-height:1.25;font-weight:700;color:${c.onSurface}}
p{margin:0;font-size:${px(14)};line-height:1.5;color:${c.muted}}
.clamp{display:-webkit-box;-webkit-line-clamp:${frame.maxLines ?? 2};-webkit-box-orient:vertical;overflow:hidden}
.more{border:0;background:none;padding:0;min-height:44px;color:${c.accentText};font:inherit;font-size:${px(14)};cursor:pointer}
.btn{display:block;width:100%;min-height:${look.shape.buttonHeight}px;border:0;border-radius:${look.shape.button}px;padding:8px 16px;font:inherit;font-size:${px(14)};line-height:1.3;font-weight:650;cursor:pointer}
.fit{display:flex;justify-content:center}.fit.al-start{justify-content:flex-start}.fit.al-end{justify-content:flex-end}.fit .btn{width:auto;max-width:100%}
.primary{background:${c.primary};color:${c.onPrimary}${look.primaryOutline ? `;border:1px solid ${c.onSurface}` : ''}}
.secondary{background:none;color:${c.accentText};box-shadow:inset 0 0 0 1.5px ${c.accentText}}
.text{background:none;color:${c.accentText}}
button:focus-visible{outline:2px solid ${c.accentText};outline-offset:2px}
hr{border:0;border-top:1px solid ${c.outline};margin:0}
.img{position:relative;overflow:hidden;border-radius:${Math.max(0, radius - 6)}px;background:${c.outline}}.img img{display:block;width:100%;height:100%;object-fit:cover}
.wide{aspect-ratio:16/9}.square{aspect-ratio:1}.tall{aspect-ratio:3/4}.img.fit{display:block}.img.fit img{height:auto}
.hot{position:absolute;border:0;padding:0;background:none;cursor:pointer}.hot:focus-visible{outline:2px solid #fff;outline-offset:-2px;background:rgba(255,255,255,.2)}
.rate{display:flex;justify-content:center;flex-wrap:wrap;gap:4px}.al-start .rate{justify-content:flex-start}.al-end .rate{justify-content:flex-end}
.star{border:0;background:none;min-width:44px;min-height:44px;font-size:28px;line-height:1;padding:4px;cursor:pointer;color:${c.outline}}.star.on{color:#f5b301}.face{filter:grayscale(1);opacity:.6}.face.on{filter:none;opacity:1}
.lab{display:block;font-size:${px(13)};color:${c.muted};margin:0 0 4px}
.cd b{display:block;font-size:${px(26)};font-variant-numeric:tabular-nums}
.code{display:flex;align-items:center;gap:8px;border:1.5px dashed ${c.outline};border-radius:${look.shape.button}px;padding:8px 10px}.code code{flex:1;font-size:${px(16)};font-weight:700;letter-spacing:.06em}
.cp{border:0;min-height:44px;min-width:44px;border-radius:${look.shape.button}px;padding:6px 12px;background:${c.primary};color:${c.onPrimary};font:inherit;font-size:${px(13)};cursor:pointer}
.dots{display:flex;justify-content:center;gap:6px;margin:${gap}px 0 0}.dot{width:8px;height:8px;padding:0;border:0;border-radius:4px;background:${c.outline};cursor:pointer}.dot[aria-current=true]{width:20px;background:${c.accentText}}`;
};
