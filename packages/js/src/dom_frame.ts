import type { CapturedFrame, PrivacyLevel } from './frames.ts';
import { fnv } from './ids.ts';
import { redactText } from './redact.ts';
import { coverText, hideField } from './sensitive.ts';

const DROP = new Set(['SCRIPT', 'NOSCRIPT', 'TEMPLATE', 'OBJECT', 'EMBED', 'PORTAL', 'META', 'BASE']);
const BOXED = new Set(['INPUT', 'TEXTAREA', 'SELECT', 'IFRAME', 'VIDEO', 'AUDIO', 'CANVAS', 'FRAME']);
const MAX_BYTES = 290_000;

const holdsPersonalData = (text: string) => {
  const plain = text.replace(/\s+/g, ' ').trim();
  return plain !== '' && redactText(plain, 100_000) !== plain;
};

const bars = (text: string) => text.replace(/\S/g, '█');

const FALLBACK_HEIGHT: Record<string, number> = { INPUT: 44, SELECT: 44, TEXTAREA: 88, IFRAME: 180, VIDEO: 200, AUDIO: 54, CANVAS: 160 };

const FIELDS = new Set(['INPUT', 'TEXTAREA', 'SELECT']);

const fieldLabel = (el: Element): string => {
  const id = el.getAttribute('id');
  const named = id ? Array.from(el.ownerDocument?.querySelectorAll('label') ?? []).find((l) => l.getAttribute('for') === id) : undefined;
  return ['aria-label', 'placeholder', 'name', 'id', 'autocomplete']
    .map((a) => el.getAttribute(a) ?? '')
    .concat(named?.textContent ?? '', el.closest('label')?.textContent ?? '')
    .join(' ')
    .replace(/[_-]+/g, ' ')
    .trim();
};

/** Shows a harmless field as it was, typed value and all. False when it must be covered. */
const showField = (copy: Element, from: Element): boolean => {
  const value = (from as HTMLInputElement).value ?? from.getAttribute('value') ?? '';
  const type = (from.getAttribute('type') ?? '').toLowerCase();
  const label = fieldLabel(from) + (/cc-|password|one-time-code/.test(from.getAttribute('autocomplete') ?? '') ? ' password' : '');
  if (type === 'file' || hideField({ value, label, type })) return false;
  copy.removeAttribute('autocomplete');
  if (from.tagName === 'INPUT') copy.setAttribute('value', value);
  else if (from.tagName === 'TEXTAREA') copy.textContent = value;
  else for (const option of Array.from(copy.querySelectorAll('option'))) option.toggleAttribute('selected', option.getAttribute('value') === value || option.textContent === value);
  return true;
};

const box = (doc: Document, from: Element): HTMLElement => {
  const r = from.getBoundingClientRect?.();
  const style = (globalThis.getComputedStyle?.(from) ?? null) as CSSStyleDeclaration | null;
  const width = r && r.width > 0 ? `${Math.round(r.width)}px` : '100%';
  const height = r && r.height > 0 ? `${Math.round(r.height)}px` : `${FALLBACK_HEIGHT[from.tagName] ?? 48}px`;
  const display = style?.display === 'inline' ? 'inline-block' : style?.display || 'block';
  const div = doc.createElement('div');
  div.setAttribute('data-engage-mask', '');
  div.setAttribute('style', `display:${display};width:${width};height:${height};box-sizing:border-box;background:#15171c;border-radius:8px;`);
  return div;
};

/**
 * A masked snapshot of the page, as `application/vnd.ft-engage.dom+json`. Default-deny: every input, select and
 * text area, anything marked `data-engage-sensitive`, iframes, video, audio and canvases become dark boxes of the
 * same size; text holding personal data becomes bars; scripts and event handlers are removed. Returns null, and
 * nothing is sent, when anything fails or it runs past the budget.
 */
export const snapshotDom = (doc: Document, level: PrivacyLevel, budgetMs = 250): CapturedFrame | null => {
  try {
    const started = Date.now();
    const body = doc.body;
    if (!body) return null;
    const originals = [body, ...Array.from(body.querySelectorAll('*'))];
    const copy = body.cloneNode(true) as HTMLElement;
    const copies = [copy, ...Array.from(copy.querySelectorAll('*'))];
    if (originals.length !== copies.length) return null;
    const replace: Array<[Element, Element]> = [];
    for (let i = 0; i < copies.length; i++) {
      const el = copies[i]!;
      const from = originals[i]!;
      for (const attr of Array.from(el.attributes)) {
        const name = attr.name.toLowerCase();
        if (name.startsWith('on') || name === 'srcdoc' || ((name === 'href' || name === 'src' || name === 'action') && /^\s*javascript:/i.test(attr.value))) {
          el.removeAttribute(attr.name);
        }
        if (name === 'value' || name === 'autocomplete') el.removeAttribute(attr.name);
      }
      const shown = level === 'sensitive' && FIELDS.has(el.tagName) && !from.closest('[data-engage-sensitive]') && showField(el, from);
      if (DROP.has(el.tagName)) {
        replace.push([el, doc.createTextNode('') as unknown as Element]);
      } else if ((BOXED.has(el.tagName) && !shown) || from.closest('[data-engage-sensitive]') === from) {
        replace.push([el, box(doc, from)]);
      } else if (el.tagName === 'IMG' || el.tagName === 'PICTURE' || el.tagName === 'svg') {
        if (level === 'structure') replace.push([el, box(doc, from)]);
        else if (el.tagName === 'IMG') {
          el.setAttribute('src', (from as HTMLImageElement).currentSrc || (from as HTMLImageElement).src || '');
          el.removeAttribute('srcset');
        }
      }
    }
    for (const [el, next] of replace) el.replaceWith(next);
    const walker = doc.createTreeWalker(copy, 4);
    const texts: Text[] = [];
    for (let n = walker.nextNode(); n; n = walker.nextNode()) texts.push(n as Text);
    for (const t of texts) {
      const value = t.nodeValue ?? '';
      if (level === 'sensitive') t.nodeValue = coverText(value);
      else if (level !== 'inputs' || holdsPersonalData(value)) t.nodeValue = bars(value);
    }
    if (Date.now() - started > budgetMs) return null;
    const css: string[] = [];
    const links: string[] = [];
    for (const el of Array.from(doc.querySelectorAll('style, link[rel~="stylesheet"]'))) {
      if (el.tagName === 'STYLE') {
        let rules = '';
        try {
          rules = Array.from((el as HTMLStyleElement).sheet?.cssRules ?? [], (r) => r.cssText).join('\n');
        } catch {
          rules = '';
        }
        css.push(rules || el.textContent || '');
      } else {
        const href = (el as HTMLLinkElement).href || el.getAttribute('href');
        if (href && /^https?:/i.test(href)) links.push(href);
      }
    }
    const view = doc.defaultView;
    const snapshot = {
      v: 1,
      w: Math.round(view?.innerWidth || doc.documentElement?.clientWidth || 390),
      h: Math.round(view?.innerHeight || doc.documentElement?.clientHeight || 760),
      sx: Math.round(view?.scrollX ?? 0),
      sy: Math.round(view?.scrollY ?? 0),
      base: view?.location?.origin ?? '',
      lang: doc.documentElement?.getAttribute('lang') ?? '',
      links,
      css: css.join('\n'),
      body: copy.outerHTML,
    };
    let json = JSON.stringify(snapshot);
    if (json.length > MAX_BYTES) json = JSON.stringify({ ...snapshot, css: '' });
    if (json.length > MAX_BYTES || Date.now() - started > budgetMs) return null;
    const bytes = new TextEncoder().encode(json);
    let binary = '';
    for (let i = 0; i < bytes.length; i += 8192) binary += String.fromCharCode(...bytes.subarray(i, i + 8192));
    const data = btoa(binary);
    return {
      data,
      mime: 'application/vnd.ft-engage.dom+json',
      width: Math.max(1, Math.min(2000, snapshot.w)),
      height: Math.max(1, Math.min(5000, snapshot.h)),
      hash: fnv(snapshot.body).padEnd(16, '0'),
      kind: 'dom',
    };
  } catch {
    return null;
  }
};
