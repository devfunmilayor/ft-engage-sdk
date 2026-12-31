import { hideNames } from './edge_ai.ts';
import { redactText } from './redact.ts';
import { SCREEN_MONTHS, SCREEN_WORDS } from './screen_words.ts';

const WORD = /\p{L}[\p{L}\p{M}'’]*/gu;
const CASED = /[\p{Lu}\p{Lt}\p{Lo}]/u;
const INITIAL = /^[A-Z]$/;
const ENDING = /'(s|re|ve|ll|d|t|m)$/;
const STREET = /\b\d+[a-z]?\b[,./-]?\s*(?:[\p{L}\p{M}'’.-]+[\s,]+){0,4}?(?:street|str|st|road|rd|avenue|ave|crescent|boulevard|blvd|expressway|highway)\b/iu;
const NAMED_PLACE = /\b\d+[A-Za-z]?\b[,./-]?\s*(?:\p{Lu}[\p{L}\p{M}'’.-]*[\s,]+){1,4}(?:Close|CLOSE|Lane|LANE|Drive|DRIVE|Way|WAY|Court|COURT|Estate|ESTATE|Layout|LAYOUT|Place|PLACE|Terrace|TERRACE)\b/u;
const UNIT = /\b(?:p\.?\s?o\.?\s?box|pmb)\s*\d|\b(?:plot|flat|block|house|apartment|apt|suite)\s*\d+[a-z]?\b[,\s]+\p{L}/iu;

/** Whether screen text reads like a street or postal address. */
export const looksLikeAddress = (value: string): boolean => {
  const text = value.replace(/\s+/g, ' ');
  return STREET.test(text) || NAMED_PLACE.test(text) || UNIT.test(text);
};

const cover = (text: string, dated: boolean) =>
  text.replace(WORD, (word) => {
    if (!CASED.test(word) || INITIAL.test(word)) return word;
    const base = word.toLowerCase().replaceAll('’', "'").replace(ENDING, '');
    return SCREEN_WORDS.has(base) || (dated && SCREEN_MONTHS.has(base)) ? word : '•'.repeat(Array.from(word).length);
  });

/**
 * Text read off a screen, ready to leave the device. An address is dropped whole. Any capitalised word that is not a
 * common interface word is covered, so a person's name on its own never leaves. Then the usual masking applies.
 */
export const screenText = (value: string, max = 120, names: (text: string) => string = hideNames): string | null => {
  if (looksLikeAddress(value)) return '•••';
  const masked = redactText(names(value), max);
  return masked === null ? null : cover(masked, /\d/.test(value));
};
