const EMAIL = /[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g;
const MONEY = /(?:[₦$€£¥₵]|\b(?:NGN|USD|EUR|GBP|GHS|KES|ZAR)\b)\s?\d[\d,.]*(?:\s\d[\d,.]*)*/gi;
const DIGITS = /\d(?:[\d\s,.\-/]*\d)?/g;

export const redactText = (value: string, max = 120): string | null => {
  const trimmed = value.replace(/\s+/g, ' ').trim();
  if (trimmed === '') return null;
  const masked = trimmed
    .replace(EMAIL, '•••@•••')
    .replace(MONEY, (m) => m.replace(/\d[\d,.\s]*/, '•••'))
    .replace(DIGITS, (run) => ((run.match(/\d/g) ?? []).length >= 4 ? run.replace(/\d/g, '•') : run));
  return Array.from(masked).slice(0, max).join('');
};
