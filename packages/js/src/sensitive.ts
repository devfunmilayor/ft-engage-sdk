/**
 * What counts as sensitive on a recorded page. Everything else is shown as it was: passwords, PINs, one-time codes,
 * card, account and identity numbers (BVN, NIN, SSN, SIN, passport), email addresses and phone numbers.
 */
const EMAIL = /[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g;
const RUN = /\+?\(?\d(?:(?:[\d ()\-/.]|,(?=\d{3}))*\d)?/g;
const BETWEEN = /\s+(?:[-–]\s+)?/;
const DATE = /^(?:\d{4}[-/.]\d{1,2}[-/.]\d{1,2}|\d{1,2}[-/.]\d{1,2}[-/.]\d{2,4})$/;
const MONEY = /(?:[₦$€£¥₵]|\b(?:NGN|USD|EUR|GBP|GHS|KES|ZAR|CAD)\b)\s?$/i;
const AMOUNT = /^\d{1,3}(?:,\d{3})+(?:\.\d+)?$|^\d+\.\d{1,2}$/;
const SSN = /^\d{3}[- ]\d{2}[- ]\d{4}$/;
const LABEL =
  /pass[\s_-]?(?:word|code|phrase)|\bpin\b|\botp\b|one.?time|(?:verification|security|auth\w*|sms|reset|confirm\w*)\s?code|\bcode sent|\bcvv\b|\bcvc\b|card[\s_-]?(?:number|no\b)|cc-|expiry|expiration|account[\s_-]?(?:number|no\b)|\biban\b|routing|sort code|\bbvn\b|\bnin\b|\bssn\b|social\s(?:security|insurance)|\bsin\b|national\s?(?:id|identity|insurance)|identi(?:ty|fication)\s?(?:number|no\b)|\bid\s?(?:number|no\b)|passport|licen[cs]e\s?(?:number|no\b)|\btax\s?id|\btin\b|voter|date of birth|\bdob\b|secret|e-?mail|phone|\btel\b|mobile\s?(?:number|no\b)/i;

/** A run that is only dates, the hour after a date, and grouped amounts. */
const harmless = (run: string) => {
  const parts = run.split(BETWEEN);
  return parts.length > 1 && parts.every((part, i) => DATE.test(part) || AMOUNT.test(part) || (i > 0 && DATE.test(parts[i - 1]!) && /^\d{1,2}$/.test(part)));
};

export const sensitiveSpans = (text: string): Array<[number, number]> => {
  const spans: Array<[number, number]> = Array.from(text.matchAll(EMAIL), (m) => [m.index, m.index + m[0].length]);
  for (const m of text.matchAll(RUN)) {
    const run = m[0];
    if (!SSN.test(run)) {
      if ((run.match(/\d/g) ?? []).length < 6 || DATE.test(run) || AMOUNT.test(run)) continue;
      if (harmless(run) || MONEY.test(text.slice(0, m.index))) continue;
    }
    spans.push([m.index, m.index + run.length]);
  }
  return spans;
};

export const coverText = (text: string) =>
  sensitiveSpans(text).reduce((out, [from, to]) => out.slice(0, from) + out.slice(from, to).replace(/\S/g, '█') + out.slice(to), text);

export const sensitiveLabel = (label: string) => LABEL.test(label);

export const hideField = (o: { value: string; label: string; type?: string }) => {
  if (['password', 'email', 'tel', 'hidden'].includes(o.type ?? '') || sensitiveLabel(o.label)) return true;
  if (sensitiveSpans(o.value).length > 0) return true;
  return o.label.trim() === '' && /^\d{3,}$/.test(o.value.replace(/ /g, ''));
};

const AMOUNTS =
  /(?:[₦$€£¥₵]|\b(?:NGN|USD|EUR|GBP|GHS|KES|ZAR|CAD)\b)\s?-?\d[\d,]*(?:\.\d+)?(?:\s?[kKmMbB]\b)?|(?<![\d.,])\d[\d,]*(?:\.\d+)?\s?(?:NGN|USD|EUR|GBP|GHS|KES|ZAR|CAD)\b|(?<![\d.,])\d{1,3}(?:,\d{3})+(?:\.\d+)?(?![\d,])|(?<![\d.,/:-])\d+\.\d{2}(?![\d./])/gi;
const AMOUNT_LABEL = /\b(?:amount|balance|salary|income)\b/i;

/** The amounts of money in `text`, as start and end offsets. */
export const amountSpans = (text: string): Array<[number, number]> => Array.from(text.matchAll(AMOUNTS), (m) => [m.index, m.index + m[0].length]);

/** Whether a field with these words holds money. */
export const amountLabel = (label: string) => AMOUNT_LABEL.test(label);
