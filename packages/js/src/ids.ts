const ALPHABET = '0123456789abcdefghijklmnopqrstuvwxyz';

const random = (length: number): string => {
  const bytes = new Uint8Array(length);
  globalThis.crypto.getRandomValues(bytes);
  return Array.from(bytes, (b) => ALPHABET[b % 36]).join('');
};

export const newInstallId = () => `inst_${random(24)}`;
export const newEventId = () => `evt_${random(24)}`;
export const newSessionId = () => `s${random(8)}`;

export const fnv = (text: string): string => {
  let hash = 0x811c9dc5;
  for (let i = 0; i < text.length; i++) {
    hash ^= text.charCodeAt(i);
    hash = Math.imul(hash, 0x01000193) >>> 0;
  }
  return hash.toString(16).padStart(8, '0');
};
