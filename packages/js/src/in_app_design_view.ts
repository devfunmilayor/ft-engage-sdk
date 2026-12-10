import { countsAsTap, runActions } from './in_app_actions.ts';
import type { ActionEnv, EngageAction } from './in_app_actions.ts';
import { countdownText } from './in_app_design.ts';
import type { DesignBlock, InAppDesign } from './in_app_design.ts';
import type { InAppMessage } from './in_app.ts';

export interface DesignLook {
  accent?: string;
  background?: string;
  text?: string;
  radius?: number;
  font?: string;
}

export interface DesignEnv {
  look: DesignLook;
  base: Pick<ActionEnv, 'onAction' | 'copy' | 'pushPermission' | 'openUrl' | 'deepLink'>;
  track(name: string, props: Record<string, string>): void;
  tapped(props: Record<string, string>): void;
  done(tapped: boolean): void;
}

export interface DrawnDesign {
  host: HTMLElement;
  focus(): void;
  destroy(report?: boolean): void;
}

const FONT = 'system-ui,-apple-system,Segoe UI,Roboto,sans-serif';
const FACES = ['😠', '🙁', '😐', '🙂', '😍'];
const OUTSIDE = ['modal', 'sheet', 'carousel', 'image'];

const css = (d: InAppDesign, look: DesignLook): string => {
  const s = d.style;
  const set: string[] = [];
  const bg = s.background ?? look.background;
  const fg = s.text ?? look.text;
  if (bg) set.push(`--bg:${bg}`);
  if (fg) set.push(`--fg:${fg}`);
  const accent = s.accent ?? look.accent;
  if (accent) set.push(`--ac:${accent}`);
  if (s.buttonText) set.push(`--bt:${s.buttonText}`);
  const radius = s.radius ?? look.radius;
  if (radius !== undefined) set.push(`--r:${radius}px`);
  if (s.overlay !== undefined) set.push(`--ov:${s.overlay}`);
  return `:host{all:initial}*{box-sizing:border-box}[hidden]{display:none!important}
.wrap{--bg:#fff;--fg:#14161c;--ln:rgba(20,22,28,.16);--ac:#5b5bf6;--bt:#fff;--r:16px;--ov:.45;position:fixed;inset:0;display:flex;justify-content:center;padding:16px;font-family:${look.font ?? FONT};z-index:2147483000;pointer-events:none}
@media(prefers-color-scheme:dark){.wrap{--bg:#16181d;--fg:#f2f3f5;--ln:rgba(242,243,245,.18)}}
${set.length ? `.wrap{${set.join(';')}}` : ''}
.top{align-items:flex-start}.center{align-items:center}.bottom{align-items:flex-end}
.modal,.sheet,.carousel,.image,.fullscreen{pointer-events:auto;background:rgba(0,0,0,var(--ov))}.fullscreen{background:none;padding:0}.sheet{padding:0}
.card{pointer-events:auto;position:relative;width:100%;max-width:420px;max-height:100%;overflow:auto;background:var(--bg);color:var(--fg);border-radius:var(--r);box-shadow:0 18px 50px rgba(0,0,0,.28);padding:20px}
.banner .card{max-width:560px;padding:14px 44px 14px 16px}.sheet .card{max-width:560px;border-radius:var(--r) var(--r) 0 0}
.fullscreen .card{max-width:none;height:100%;border-radius:0;display:flex;flex-direction:column;justify-content:center}
.image .card{background:none;box-shadow:none;padding:0;max-width:460px;overflow:visible}.image .img{margin:0}
@keyframes pop{from{opacity:0;transform:scale(.96)}to{opacity:1;transform:none}}@keyframes fade{from{opacity:0}to{opacity:1}}@keyframes slide{from{opacity:0;transform:translateY(24px)}to{opacity:1;transform:none}}
.a-pop{animation:pop .2s ease-out}.a-fade{animation:fade .2s ease-out}.a-slide{animation:slide .24s ease-out}
@media(prefers-reduced-motion:reduce){.card{animation:none}}
h2{margin:0 0 8px;font-size:20px;line-height:1.25;font-weight:700}p{margin:0 0 12px;font-size:14px;line-height:1.5;opacity:.85}
.img{position:relative;overflow:hidden;border-radius:max(0px,calc(var(--r) - 6px));margin:0 0 12px;background:var(--ln)}.img img{display:block;width:100%;height:100%;object-fit:cover}
.wide{aspect-ratio:16/9}.square{aspect-ratio:1}.tall{aspect-ratio:3/4}.fit img{height:auto}
.hot{position:absolute;border:0;padding:0;background:none;cursor:pointer}.hot:focus-visible{outline:2px solid #fff;outline-offset:-2px;background:rgba(255,255,255,.2)}
.btn{display:block;width:100%;border:0;border-radius:10px;padding:11px 14px;font:inherit;font-weight:650;cursor:pointer;margin:0 0 8px}
.primary{background:var(--ac);color:var(--bt)}.secondary{background:none;color:var(--ac);box-shadow:inset 0 0 0 1.5px var(--ac)}.text{background:none;color:var(--fg);opacity:.8}
button:focus-visible{outline:2px solid var(--ac);outline-offset:2px}
hr{border:0;border-top:1px solid var(--ln);margin:12px 0}
.rate{display:flex;justify-content:center;gap:4px;margin:0 0 12px}.star{border:0;background:none;font-size:28px;line-height:1;padding:4px;cursor:pointer;color:var(--ln)}.star.on{color:#f5b301}.face{filter:grayscale(1);opacity:.6}.face.on{filter:none;opacity:1}
.lab{display:block;font-size:13px;opacity:.7;margin:0 0 4px;text-align:center}
.cd{text-align:center;margin:0 0 12px}.cd b{display:block;font-size:26px;font-variant-numeric:tabular-nums}
.code{display:flex;align-items:center;gap:8px;border:1.5px dashed var(--ln);border-radius:10px;padding:8px 10px;margin:0 0 12px}.code code{flex:1;font-size:16px;font-weight:700;letter-spacing:.06em}
.cp{border:0;border-radius:8px;padding:6px 10px;background:var(--ac);color:var(--bt);font:inherit;font-size:13px;cursor:pointer}
.x{position:absolute;top:8px;right:8px;width:32px;height:32px;border:0;border-radius:16px;background:none;color:inherit;font-size:20px;line-height:32px;cursor:pointer;opacity:.65}.x:hover,.x:focus-visible{opacity:1}.image .x{background:rgba(0,0,0,.5);color:#fff;opacity:1}
.dots{display:flex;justify-content:center;gap:6px;margin:6px 0 0}.dot{width:8px;height:8px;padding:0;border:0;border-radius:4px;background:var(--ln);cursor:pointer}.dot[aria-current=true]{width:20px;background:var(--ac)}`;
};

/**
 * Draws a version 2 design in a shadow root: pages of blocks with the layout, style and animation the console chose.
 * Text is set as text, never as HTML. Esc closes, Tab stays inside dialogs, arrow keys and swipes turn pages.
 */
export const drawDesign = (doc: Document, m: InAppMessage, d: InAppDesign, env: DesignEnv): DrawnDesign => {
  const el = <K extends keyof HTMLElementTagNameMap>(tag: K, cls = '', text?: string): HTMLElementTagNameMap[K] => {
    const e = doc.createElement(tag);
    if (cls) e.className = cls;
    if (text !== undefined) e.textContent = text;
    return e;
  };
  const timers: Array<{ clear: () => void }> = [];
  const every = (fn: () => void, ms: number) => {
    const id = setInterval(fn, ms);
    timers.push({ clear: () => clearInterval(id) });
  };
  const later = (fn: () => void, ms: number) => {
    const id = setTimeout(fn, ms);
    timers.push({ clear: () => clearTimeout(id) });
  };
  const previous = doc.activeElement as HTMLElement | null;
  let page = 0;
  let tapped = false;
  let gone = false;
  const pageEls: HTMLElement[] = [];
  const dotEls: HTMLElement[] = [];
  const goto = (n: number) => {
    page = Math.max(0, Math.min(pageEls.length - 1, n));
    pageEls.forEach((p, i) => (i === page ? p.removeAttribute('hidden') : p.setAttribute('hidden', '')));
    dotEls.forEach((dot, i) => dot.setAttribute('aria-current', String(i === page)));
  };

  const destroy = (report = true) => {
    if (gone) return;
    gone = true;
    timers.forEach((t) => t.clear());
    doc.removeEventListener('keydown', onKey);
    host.remove();
    try {
      previous?.focus?.();
    } catch {
      /* the element is gone */
    }
    if (report) env.done(tapped);
  };

  const press = async (actions: EngageAction[], label: string) => {
    if (gone) return;
    if (countsAsTap(actions) && !tapped) {
      tapped = true;
      env.tapped(label ? { button: label.slice(0, 60) } : {});
    }
    let close = false;
    await runActions(actions, {
      ...env.base,
      close: () => {
        close = true;
      },
      page: goto,
      track: (event, value) => env.track(event, { message: m.id, ...(value ? { value } : {}) }),
    });
    if (close) destroy();
  };

  const block = (b: DesignBlock): HTMLElement => {
    switch (b.type) {
      case 'heading':
        return el('h2', '', b.text);
      case 'text':
        return el('p', '', b.text);
      case 'divider':
        return el('hr');
      case 'spacer': {
        const s = el('div');
        s.setAttribute('style', `height:${b.size}px`);
        return s;
      }
      case 'image': {
        const box = el('div', `img ${b.aspect}`);
        const img = el('img');
        img.setAttribute('src', b.url);
        img.setAttribute('alt', b.alt);
        img.addEventListener('error', () => box.setAttribute('style', 'display:none'));
        box.appendChild(img);
        for (const h of b.hotspots) {
          const hot = el('button', 'hot');
          hot.setAttribute('type', 'button');
          hot.setAttribute('aria-label', h.label || 'Open');
          hot.setAttribute('style', `left:${h.x * 100}%;top:${h.y * 100}%;width:${h.w * 100}%;height:${h.h * 100}%`);
          hot.addEventListener('click', () => void press(h.actions, h.label));
          box.appendChild(hot);
        }
        return box;
      }
      case 'button': {
        const btn = el('button', `btn ${b.style}`, b.label);
        btn.setAttribute('type', 'button');
        btn.addEventListener('click', () => void press(b.actions, b.label));
        return btn;
      }
      case 'rating': {
        const group = el('div', 'rate');
        group.setAttribute('role', 'group');
        group.setAttribute('aria-label', b.label || 'Rating');
        const stars: HTMLElement[] = [];
        for (let i = 1; i <= 5; i++) {
          const star = el('button', b.kind === 'emoji' ? 'star face' : 'star', b.kind === 'emoji' ? FACES[i - 1] : '★');
          star.setAttribute('type', 'button');
          star.setAttribute('aria-label', `${i} of 5`);
          star.setAttribute('aria-pressed', 'false');
          star.addEventListener('click', () => {
            stars.forEach((s, k) => {
              const on = b.kind === 'emoji' ? k === i - 1 : k < i;
              s.className = `${b.kind === 'emoji' ? 'star face' : 'star'}${on ? ' on' : ''}`;
              s.setAttribute('aria-pressed', String(k === i - 1));
            });
            env.track(b.event, { message: m.id, value: String(i) });
          });
          stars.push(star);
          group.appendChild(star);
        }
        if (!b.label) return group;
        const wrapRate = el('div');
        wrapRate.appendChild(el('span', 'lab', b.label));
        wrapRate.appendChild(group);
        return wrapRate;
      }
      case 'countdown': {
        const box = el('div', 'cd');
        if (b.label) box.appendChild(el('span', 'lab', b.label));
        const time = el('b', '', countdownText(b.until - Date.now()));
        box.appendChild(time);
        every(() => (time.textContent = countdownText(b.until - Date.now())), 1000);
        return box;
      }
      case 'code': {
        const box = el('div');
        if (b.label) box.appendChild(el('span', 'lab', b.label));
        const row = el('div', 'code');
        row.appendChild(el('code', '', b.code));
        const copy = el('button', 'cp', 'Copy');
        copy.setAttribute('type', 'button');
        copy.addEventListener('click', () => {
          void Promise.resolve(env.base.copy(b.code))
            .then(() => {
              copy.textContent = 'Copied';
              later(() => (copy.textContent = 'Copy'), 1500);
            })
            .catch(() => undefined);
        });
        row.appendChild(copy);
        box.appendChild(row);
        return box;
      }
    }
  };

  const host = el('div');
  host.setAttribute('data-engage-sensitive', '');
  const root = host.attachShadow({ mode: 'open' });
  const style = el('style');
  style.textContent = css(d, env.look);
  const wrap = el('div', `wrap ${d.layout} ${d.position}`);
  const card = el('div', `card a-${d.style.animation ?? (d.layout === 'sheet' || d.layout === 'banner' ? 'slide' : d.layout === 'fullscreen' ? 'fade' : 'pop')}`);
  const modalLike = d.layout !== 'banner';
  card.setAttribute('role', modalLike ? 'dialog' : 'status');
  if (modalLike) card.setAttribute('aria-modal', 'true');
  const first = d.pages[0]?.blocks.find((b): b is Extract<DesignBlock, { type: 'heading' }> => b.type === 'heading');
  card.setAttribute('aria-label', first?.text ?? 'Message');
  const pages = el('div', 'pages');
  for (const p of d.pages) {
    const pe = el('div', 'page');
    for (const b of p.blocks) pe.appendChild(block(b));
    pageEls.push(pe);
    pages.appendChild(pe);
  }
  card.appendChild(pages);
  if (d.layout === 'carousel' && d.pages.length > 1) {
    const dots = el('div', 'dots');
    d.pages.forEach((_p, i) => {
      const dot = el('button', 'dot');
      dot.setAttribute('type', 'button');
      dot.setAttribute('aria-label', `Page ${i + 1} of ${d.pages.length}`);
      dot.addEventListener('click', () => goto(i));
      dotEls.push(dot);
      dots.appendChild(dot);
    });
    card.appendChild(dots);
  }
  if (d.style.closeButton !== false) {
    const x = el('button', 'x', '×');
    x.setAttribute('type', 'button');
    x.setAttribute('aria-label', 'Close');
    x.addEventListener('click', () => destroy());
    card.appendChild(x);
  }
  goto(0);
  let swipeFrom: number | null = null;
  pages.addEventListener('pointerdown', (e) => (swipeFrom = (e as PointerEvent).clientX));
  pages.addEventListener('pointerup', (e) => {
    if (swipeFrom === null) return;
    const dx = (e as PointerEvent).clientX - swipeFrom;
    swipeFrom = null;
    if (Math.abs(dx) > 50) goto(page + (dx < 0 ? 1 : -1));
  });
  if (d.style.dismissOnTapOutside !== false && OUTSIDE.includes(d.layout)) wrap.addEventListener('click', (e) => e.target === wrap && destroy());
  wrap.appendChild(card);
  root.appendChild(style);
  root.appendChild(wrap);

  const focusables = () => (Array.from(wrap.querySelectorAll('button')) as HTMLElement[]).filter((b) => !b.closest('[hidden]'));
  const onKey = (e: KeyboardEvent) => {
    if (e.key === 'Escape') destroy();
    else if (e.key === 'ArrowRight' && pageEls.length > 1) goto(page + 1);
    else if (e.key === 'ArrowLeft' && pageEls.length > 1) goto(page - 1);
    else if (e.key === 'Tab' && modalLike) {
      const all = focusables();
      if (all.length === 0) return;
      const active = (root as unknown as { activeElement?: Element | null }).activeElement ?? null;
      const at = active ? all.indexOf(active as HTMLElement) : -1;
      if (at === -1 || (e.shiftKey && at === 0) || (!e.shiftKey && at === all.length - 1)) {
        e.preventDefault();
        all[e.shiftKey && at !== -1 ? all.length - 1 : 0]!.focus();
      }
    }
  };
  doc.addEventListener('keydown', onKey);
  return {
    host,
    focus: () => {
      const target = (card.querySelector('.primary') ?? focusables()[0]) as HTMLElement | null;
      try {
        target?.focus();
      } catch {
        /* not focusable here */
      }
    },
    destroy,
  };
};
