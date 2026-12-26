/**
 * Where secrets are entered on a page. A touch there is kept as the whole area only: never a key, a position or a
 * label.
 */
import type { Zone } from './frames.ts';

const MARKED = '[data-engage-secure],[data-engage-sensitive]';
const SECRET_FIELD =
  'input[type="password"],input[autocomplete="one-time-code"],input[autocomplete^="cc-"],input[autocomplete="current-password"],input[autocomplete="new-password"]';
const SECRET_WORDS = /\bpin\b|passcode|password|\botp\b|one.?time|\bcvv\b|verification code/i;
const HEADINGS = 'h1,h2,h3,label,legend,[role=heading]';

const rectOf = (el: Element): Zone | null => {
  const r = el.getBoundingClientRect?.();
  return r && r.width > 0 && r.height > 0 ? [Math.max(0, Math.round(r.left)), Math.max(0, Math.round(r.top)), Math.round(r.width), Math.round(r.height)] : null;
};

/** Nine or more different single-digit keys and no larger numbers. */
const holdsKeys = (node: Element): boolean => {
  const keys = new Set<string>();
  for (const leaf of Array.from(node.querySelectorAll('*'))) {
    if (leaf.children.length > 0) continue;
    const value = (leaf.textContent ?? '').trim();
    if (/^\d$/.test(value)) keys.add(value);
    else if (/^\d{2,}$/.test(value)) return false;
  }
  return keys.size >= 9;
};

const holdsPad = (node: Element): boolean => holdsKeys(node) || Array.from(node.children).some(holdsPad);

/** The number pad around `el`: the smallest box that holds the keys. */
export const keypadOf = (el: Element): Element | null => {
  for (let node: Element | null = el, depth = 0; node && depth < 8; node = node.parentElement, depth++) {
    if (node.tagName === 'BODY' || node.tagName === 'HTML') return null;
    if (holdsKeys(node)) return Array.from(node.children).some(holdsPad) ? null : node;
  }
  return null;
};

export const secretPage = (doc: Document): boolean =>
  SECRET_WORDS.test([doc.title ?? '', ...Array.from(doc.querySelectorAll(HEADINGS), (e) => e.textContent ?? '')].join(' '));

/** The secret area a click on `target` belongs to, or null when its position may be kept. */
export const secureZone = (target: Element, label: string | null, view: { innerWidth: number; innerHeight: number }): Zone | null => {
  const whole: Zone = [0, Math.round(view.innerHeight * 0.4), Math.round(view.innerWidth) || 1, Math.round(view.innerHeight * 0.6) || 1];
  const marked = target.closest(MARKED);
  if (marked) return rectOf(marked) ?? whole;
  const field = target.closest(SECRET_FIELD) ?? target.closest('label')?.querySelector(SECRET_FIELD);
  if (field) return rectOf(field) ?? whole;
  const pad = keypadOf(target);
  if (pad) return rectOf(pad) ?? whole;
  const doc = target.ownerDocument;
  const typed = Array.from(doc.querySelectorAll(SECRET_FIELD)).some((f) => !f.hasAttribute('readonly') && f.getAttribute('inputmode') !== 'none');
  if (typed || doc.querySelector('[data-engage-secure]') || !secretPage(doc) && !doc.querySelector(SECRET_FIELD)) return null;
  return label && /\p{L}{2,}/u.test(label) ? null : whole;
};
