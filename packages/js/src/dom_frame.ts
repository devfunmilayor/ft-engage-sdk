import type { CapturedFrame, PrivacyLevel } from './frames.ts';
import { fnv } from './ids.ts';
import { redactText } from './redact.ts';
import { coverText, hideField, sensitiveSpans } from './sensitive.ts';

const DROP = new Set(['SCRIPT', 'NOSCRIPT', 'TEMPLATE', 'OBJECT', 'EMBED', 'PORTAL', 'META', 'BASE']);
const BOXED = new Set(['INPUT', 'TEXTAREA', 'SELECT', 'IFRAME', 'VIDEO', 'AUDIO', 'CANVAS', 'FRAME']);
const MAX_BYTES = 290_000;

/** Attribute values that only say how something looks, safe to keep so the page's own styles still match. */
const STATES = new Set(['', 'true', 'false', 'light', 'dark', 'open', 'closed', 'active', 'inactive', 'checked', 'unchecked', 'on', 'off', 'disabled', 'selected', 'page', 'horizontal', 'vertical']);

const scrubAttributes = (el: Element) => {
  for (const attr of Array.from(el.attributes)) {
    const name = attr.name.toLowerCase();
    const value = attr.value;
    const link = (el.tagName === 'A' || el.tagName === 'AREA' || el.tagName === 'a') && (name === 'href' || name === 'xlink:href');
    if (name.startsWith('on') || ['srcdoc', 'value', 'autocomplete', 'srcset', 'ping', 'action', 'formaction'].includes(name)) el.removeAttribute(attr.name);
    else if ((name === 'href' || name === 'src') && /^\s*javascript:/i.test(value)) el.removeAttribute(attr.name);
    else if (link) el.setAttribute(attr.name, '#');
    else if (name === 'title' || name === 'alt' || name.startsWith('aria-') || name.startsWith('data-')) {
      if (!STATES.has(value)) el.removeAttribute(attr.name);
    } else if (!/^(src|href|style|d|points|viewbox|transform)$/.test(name) && sensitiveSpans(value).length > 0) el.removeAttribute(attr.name);
  }
};

const personalUrl = (url: string) => {
  if (url.startsWith('data:')) return false;
  try {
    return sensitiveSpans(decodeURIComponent(url)).length > 0;
  } catch {
    return true;
  }
};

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

/** Not on screen at all, such as a file input behind a button or a tracking frame. */
const unseen = (from: Element, style: CSSStyleDeclaration | null): boolean => {
  const r = from.getBoundingClientRect?.();
  const laidOut = (from.ownerDocument?.body?.getBoundingClientRect?.().width ?? 0) > 0;
  return from.getAttribute('type') === 'hidden' || (laidOut && r !== undefined && (r.width === 0 || r.height === 0)) || style?.display === 'none' || style?.visibility === 'hidden' || style?.opacity === '0';
};

const box = (doc: Document, from: Element): HTMLElement => {
  const r = from.getBoundingClientRect?.();
  const style = (globalThis.getComputedStyle?.(from) ?? null) as CSSStyleDeclaration | null;
  if (unseen(from, style)) {
    const none = doc.createElement('div');
    none.setAttribute('style', style?.visibility === 'hidden' && r ? `visibility:hidden;width:${Math.round(r.width)}px;height:${Math.round(r.height)}px;` : 'display:none;');
    return none;
  }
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
      scrubAttributes(el);
      const shown = level === 'sensitive' && FIELDS.has(el.tagName) && !from.closest('[data-engage-sensitive]') && showField(el, from);
      if (DROP.has(el.tagName)) {
        replace.push([el, doc.createTextNode('') as unknown as Element]);
      } else if ((BOXED.has(el.tagName) && !shown) || from.closest('[data-engage-sensitive]') === from) {
        replace.push([el, box(doc, from)]);
      } else if (el.tagName === 'IMG' || el.tagName === 'PICTURE' || el.tagName === 'svg') {
        if (level === 'structure') replace.push([el, box(doc, from)]);
        else if (el.tagName === 'IMG') {
          const src = (from as HTMLImageElement).currentSrc || (from as HTMLImageElement).src || '';
          if (personalUrl(src)) replace.push([el, box(doc, from)]);
          else el.setAttribute('src', src);
        }
      }
    }
    for (const [el, next] of replace) el.replaceWith(next);
    const comments = doc.createTreeWalker(copy, 128);
    const gone: Node[] = [];
    for (let n = comments.nextNode(); n; n = comments.nextNode()) gone.push(n);
    for (const n of gone) n.parentNode?.removeChild(n);
    for (const el of Array.from(copy.querySelectorAll('title,desc'))) el.remove();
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
