import type { InAppSize } from './adapt/size.ts';
import type { FtEngage } from './client.ts';
import { SLOT_ID } from './in_app.ts';
import type { InAppMessage } from './in_app.ts';
import { runActions, safeUrl } from './in_app_actions.ts';
import type { ActionHandler } from './in_app_actions.ts';
import { drawDesign } from './in_app_design_view.ts';
import type { DesignEnv, DrawnDesign } from './in_app_design_view.ts';
import type { EngageDesign } from './adapt/theme.ts';
import { watchPage, webAppLook, webLookEnv } from './in_app_theme_web.ts';

export interface InAppStyle {
  accent?: string;
  background?: string;
  text?: string;
  radius?: number;
  font?: string;
}

const CSS = (s: Required<InAppStyle>) => `
:host{all:initial}
.wrap{position:fixed;inset:0;display:flex;justify-content:center;pointer-events:none;z-index:2147483000;font-family:${s.font};padding:16px;box-sizing:border-box}
.wrap.top{align-items:flex-start}.wrap.center{align-items:center}.wrap.bottom{align-items:flex-end}
.wrap.modal{background:rgba(0,0,0,.45);pointer-events:auto}
.card{pointer-events:auto;position:relative;max-width:420px;width:100%;background:${s.background};color:${s.text};border-radius:${s.radius}px;box-shadow:0 18px 50px rgba(0,0,0,.28);padding:20px;box-sizing:border-box;animation:in .22s ease-out}
.banner .card{max-width:560px;padding:14px 44px 14px 16px}
@keyframes in{from{opacity:0;transform:translateY(8px) scale(.98)}to{opacity:1;transform:none}}
@media (prefers-reduced-motion:reduce){.card{animation:none}}
img{display:block;width:100%;max-height:200px;object-fit:cover;border-radius:${Math.max(0, s.radius - 6)}px;margin:0 0 12px}
h2{margin:0 0 6px;font-size:18px;line-height:1.3;font-weight:700}
p{margin:0 0 12px;font-size:14px;line-height:1.5;opacity:.85}
.go{display:block;width:100%;border:0;border-radius:10px;padding:11px 14px;background:${s.accent};color:#fff;font:inherit;font-weight:650;cursor:pointer;margin:0 0 4px}
.x{position:absolute;top:8px;right:8px;width:32px;height:32px;border:0;border-radius:16px;background:transparent;color:inherit;font-size:20px;line-height:32px;cursor:pointer;opacity:.6}
.x:hover,.x:focus-visible{opacity:1}`;

const safeLink = (url: string | null): string | null => (url ? safeUrl(url) : null);

/** Builds the card for one message. Text is set as text, never as HTML. */
export const buildCard = (doc: Document, m: InAppMessage, act: (how: 'clicked' | 'dismissed') => void): HTMLElement => {
  const card = doc.createElement('div');
  card.className = 'card';
  card.setAttribute('role', m.layout === 'modal' ? 'dialog' : 'status');
  card.setAttribute('aria-label', m.title);
  for (const part of m.parts) {
    if (part === 'image' && m.imageUrl) {
      const img = doc.createElement('img');
      img.setAttribute('src', m.imageUrl);
      img.setAttribute('alt', '');
      card.appendChild(img);
    } else if (part === 'title') {
      const h = doc.createElement('h2');
      h.textContent = m.title;
      card.appendChild(h);
    } else if (part === 'body') {
      const p = doc.createElement('p');
      p.textContent = m.body;
      card.appendChild(p);
    } else if (part === 'button' && m.buttonLabel) {
      const b = doc.createElement('button');
      b.className = 'go';
      b.textContent = m.buttonLabel;
      b.addEventListener('click', () => act('clicked'));
      card.appendChild(b);
    }
  }
  const x = doc.createElement('button');
  x.className = 'x';
  x.setAttribute('aria-label', 'Close');
  x.textContent = '×';
  x.addEventListener('click', () => act('dismissed'));
  card.appendChild(x);
  return card;
};

/** What a custom design (`layout: 'custom'`) gets, so your app can draw it and still report what the person did. */
export interface CustomInApp {
  id: string;
  /** The payload you set in the console. */
  custom: Record<string, unknown>;
  /** The size set in the console, for your own drawing to follow. */
  size?: InAppSize;
  /** The person tapped something; `button` says what, for reports. */
  tap(button?: string): void;
  /** The message is done: it reports a dismissal, or nothing more if a tap was already reported. */
  close(): void;
}

export interface MountInAppOptions {
  document?: Document;
  style?: InAppStyle;
  /** What messages designed to match your app should use where the page does not say. CSS variables work too. */
  design?: EngageDesign;
  /** Deprecated: use `onAction`. Opens links when your app does not handle them. */
  open?: (url: string) => void;
  /** Called for `openScreen`, `openUrl`, `deepLink`, `openChat` and `pushPermission`. Return true when your app handled it. */
  onAction?: ActionHandler;
  /** Draws designs whose layout is `custom`. */
  onCustom?: (info: CustomInApp) => void;
}

const actionBase = (options: MountInAppOptions) => {
  const openUrl = (url: string) => {
    if (options.open) return options.open(url);
    const w = globalThis.window as Window | undefined;
    try {
      if (w && new URL(url, w.location.href).origin !== w.location.origin) w.open(url, '_blank', 'noopener');
      else globalThis.location?.assign(url);
    } catch {
      globalThis.location?.assign(url);
    }
  };
  return {
    onAction: options.onAction,
    openUrl,
    deepLink: (url: string) => (options.open ? options.open(url) : globalThis.location?.assign(url)),
    copy: (value: string) => globalThis.navigator?.clipboard?.writeText(value),
    pushPermission: () => (globalThis as { Notification?: { requestPermission?: () => Promise<unknown> } }).Notification?.requestPermission?.(),
  };
};

const adapting = (doc: Document, options: MountInAppOptions): Pick<DesignEnv, 'theme' | 'watch'> => ({
  theme: () => webLookEnv(doc, options),
  watch: (changed) => watchPage(doc, changed),
});

/**
 * Says this page draws adaptive designs and slots, and reports its look once the theme has settled and again when it
 * changes. Returns a function that stops.
 */
const announce = (engage: FtEngage, doc: Document, options: MountInAppOptions): (() => void) => {
  engage.drawsInApp();
  if (engage.config.shareDesign === false) return () => undefined;
  let timer: ReturnType<typeof setTimeout>;
  const soon = () => {
    clearTimeout(timer);
    timer = setTimeout(() => {
      try {
        const look = webAppLook(doc, options);
        if (look) void engage.reportAppLook(look);
      } catch {
        // Reading the page's look never gets in the way of the page.
      }
    }, 2000);
    (timer as unknown as { unref?: () => void }).unref?.();
  };
  soon();
  const unwatch = watchPage(doc, soon);
  return () => {
    clearTimeout(timer);
    unwatch();
  };
};

/**
 * Draws in-app messages on a web page, in a shadow root so your styles and theirs never mix. Works in any
 * framework; in React call it once in a `useEffect` and return the function it gives you.
 */
export const mountInApp = (engage: FtEngage, options: MountInAppOptions = {}): (() => void) => {
  const engine = engage.inApp;
  if (!engine) return () => undefined;
  const doc = options.document ?? globalThis.document;
  const style: Required<InAppStyle> = { accent: '#5b5bf6', background: '#ffffff', text: '#14161c', radius: 16, font: 'system-ui,-apple-system,Segoe UI,Roboto,sans-serif', ...options.style };
  const base = actionBase(options);
  const stopAnnouncing = announce(engage, doc, options);
  let host: HTMLElement | null = null;
  let drawn: DrawnDesign | null = null;
  const remove = () => {
    drawn?.destroy(false);
    drawn = null;
    host?.remove();
    host = null;
  };
  const stop = engine.subscribe((m) => {
    remove();
    const design = m.design;
    if (design?.layout === 'custom' && options.onCustom) {
      void engine.shown(m);
      let tapped = false;
      let ended = false;
      options.onCustom({
        id: m.id,
        custom: design.custom ?? {},
        ...(design.size ? { size: design.size } : {}),
        tap: (button) => {
          if (tapped || ended) return;
          tapped = true;
          engine.tapped(m, button ? { button: button.slice(0, 60) } : {});
        },
        close: () => {
          if (ended) return;
          ended = true;
          if (tapped) engine.release(m);
          else engine.dismissed(m);
        },
      });
      return;
    }
    if (design && design.pages.length > 0) {
      drawn = drawDesign(doc, m, design, {
        ...adapting(doc, options),
        look: options.style ?? {},
        base,
        track: (name, props) => engage.track(name, props),
        tapped: (props) => engine.tapped(m, props),
        done: (tapped) => {
          drawn = null;
          if (tapped) engine.release(m);
          else engine.dismissed(m);
        },
      });
      doc.body.appendChild(drawn.host);
      drawn.measure();
      drawn.focus();
      void engine.shown(m);
      return;
    }
    host = doc.createElement('div');
    host.setAttribute('data-engage-sensitive', '');
    const root = host.attachShadow({ mode: 'open' });
    const css = doc.createElement('style');
    css.textContent = CSS(style);
    const wrap = doc.createElement('div');
    wrap.className = `wrap ${m.position} ${m.layout}`;
    const act = (how: 'clicked' | 'dismissed') => {
      remove();
      if (how === 'clicked') {
        engine.clicked(m);
        const link = safeLink(m.actionUrl);
        if (link) {
          const kind = /^(https?:|\/)/i.test(link) ? 'openUrl' : 'deepLink';
          void runActions([{ type: kind, url: link }], { ...base, close: () => undefined, page: () => undefined, track: () => undefined });
        }
      } else engine.dismissed(m);
    };
    wrap.appendChild(buildCard(doc, m, act));
    if (m.layout === 'modal') wrap.addEventListener('click', (e) => e.target === wrap && act('dismissed'));
    root.appendChild(css);
    root.appendChild(wrap);
    doc.body.appendChild(host);
    void engine.shown(m);
  });
  const stopWithdrawals = engine.onWithdraw(remove);
  return () => {
    stopAnnouncing();
    stop();
    stopWithdrawals();
    remove();
  };
};

export interface MountSlotOptions extends MountInAppOptions {
  /** The screen the slot is on, as you want the console to name it. The screen being tracked by default. */
  screen?: string;
}

/**
 * Fills `target`, a place inside your own page, with the message the console put in the slot `id`: a banner or a
 * carousel, the highest priority one first. An empty slot takes no space. The slot is reported so the console can
 * offer it. Returns a function that takes it down. Use one line per slot:
 *
 *     mountSlot(engage, document.getElementById('home-top')!, 'home_top');
 */
export const mountSlot = (engage: FtEngage, target: HTMLElement, id: string, options: MountSlotOptions = {}): (() => void) => {
  const engine = engage.inApp;
  if (!engine || !SLOT_ID.test(id)) return () => undefined;
  const doc = options.document ?? target.ownerDocument;
  const stopAnnouncing = announce(engage, doc, options);
  const before = target.style?.display ?? '';
  let drawn: DrawnDesign | null = null;
  let key = '';
  let seeing: { disconnect(): void } | null = null;
  const clear = () => {
    seeing?.disconnect();
    seeing = null;
    drawn?.destroy(false);
    drawn = null;
  };
  /** Counts the view once the card is on screen, where the browser can tell. */
  const whenSeen = (m: InAppMessage, el: HTMLElement) => {
    const Observer = (doc.defaultView as unknown as { IntersectionObserver?: typeof IntersectionObserver } | null)?.IntersectionObserver ?? globalThis.IntersectionObserver;
    if (!Observer) return engine.slotShown(m);
    const observer = new Observer(
      (entries) => {
        if (!entries.some((e) => e.isIntersecting)) return;
        observer.disconnect();
        engine.slotShown(m);
      },
      { threshold: 0.5 },
    );
    observer.observe(el);
    seeing = observer;
  };
  const report = () => {
    const box = target.getBoundingClientRect?.();
    const width = box?.width || target.parentElement?.clientWidth || undefined;
    void engage.slotSeen({ id, ...(options.screen ? { screen: options.screen } : {}), ...(width ? { width } : {}), ...(drawn && box?.height ? { height: box.height } : {}) });
  };
  const fill = () => {
    const m = engine.slotMessage(id);
    const next = m ? JSON.stringify([m.id, m.updatedAt, m.design]) : '';
    if (next === key) return;
    key = next;
    clear();
    if (!m?.design) {
      if (target.style) target.style.display = 'none';
      return;
    }
    const view = drawDesign(doc, m, m.design, {
      ...adapting(doc, options),
      inline: true,
      look: options.style ?? {},
      base: actionBase(options),
      track: (name, props) => engage.track(name, props),
      tapped: (props) => engine.tapped(m, props),
      done: (tapped) => {
        if (drawn === view) drawn = null;
        engine.slotClosed(m, tapped);
      },
    });
    drawn = view;
    if (target.style) target.style.display = before;
    target.appendChild(view.host);
    view.measure();
    whenSeen(m, view.host);
    report();
  };
  const stop = engine.onChange(fill);
  if (target.style) target.style.display = 'none';
  fill();
  // Reported after the page has laid out, so the slot has a width.
  const first = setTimeout(report, 0);
  void engine.refresh().catch(() => undefined);
  return () => {
    clearTimeout(first);
    stop();
    stopAnnouncing();
    clear();
    if (target.style) target.style.display = before;
  };
};
