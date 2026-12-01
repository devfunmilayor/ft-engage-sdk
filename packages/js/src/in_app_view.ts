import type { FtEngage } from './client.ts';
import type { InAppMessage } from './in_app.ts';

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

const safeLink = (url: string | null): string | null => {
  if (!url) return null;
  try {
    const u = new URL(url, 'https://placeholder.invalid');
    return u.protocol === 'javascript:' || u.protocol === 'data:' ? null : url;
  } catch {
    return null;
  }
};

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

/**
 * Draws in-app messages on a web page, in a shadow root so your styles and theirs never mix. Works in any
 * framework; in React call it once in a `useEffect` and return the function it gives you.
 */
export const mountInApp = (engage: FtEngage, options: { document?: Document; style?: InAppStyle; open?: (url: string) => void } = {}): (() => void) => {
  const engine = engage.inApp;
  if (!engine) return () => undefined;
  const doc = options.document ?? globalThis.document;
  const style: Required<InAppStyle> = { accent: '#5b5bf6', background: '#ffffff', text: '#14161c', radius: 16, font: 'system-ui,-apple-system,Segoe UI,Roboto,sans-serif', ...options.style };
  const open = options.open ?? ((url: string) => globalThis.location?.assign(url));
  let host: HTMLElement | null = null;
  const remove = () => {
    host?.remove();
    host = null;
  };
  const stop = engine.subscribe((m) => {
    remove();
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
        if (link) open(link);
      } else engine.dismissed(m);
    };
    wrap.appendChild(buildCard(doc, m, act));
    if (m.layout === 'modal') wrap.addEventListener('click', (e) => e.target === wrap && act('dismissed'));
    root.appendChild(css);
    root.appendChild(wrap);
    doc.body.appendChild(host);
    void engine.shown(m);
  });
  return () => {
    stop();
    remove();
  };
};
