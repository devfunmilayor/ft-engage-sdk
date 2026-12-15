import { gcm } from '@noble/ciphers/aes.js';
import { p256 } from '@noble/curves/nist.js';
import { hkdf } from '@noble/hashes/hkdf.js';
import { sha256 } from '@noble/hashes/sha2.js';

const LABEL = 'ft-engage-envelope-v1';
const TAG = 16;
const text = new TextEncoder();
const utf8 = new TextDecoder();
const ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

export const toBase64 = (bytes: Uint8Array): string => {
  let out = '';
  for (let i = 0; i < bytes.length; i += 3) {
    const n = (bytes[i]! << 16) | ((bytes[i + 1] ?? 0) << 8) | (bytes[i + 2] ?? 0);
    out += ALPHABET[(n >> 18) & 63]! + ALPHABET[(n >> 12) & 63]! + (i + 1 < bytes.length ? ALPHABET[(n >> 6) & 63]! : '=') + (i + 2 < bytes.length ? ALPHABET[n & 63]! : '=');
  }
  return out;
};

export const fromBase64 = (value: string): Uint8Array => {
  const clean = value.replace(/=+$/, '');
  const out = new Uint8Array(Math.floor((clean.length * 3) / 4));
  let bits = 0;
  let acc = 0;
  let at = 0;
  for (const ch of clean) {
    acc = (acc << 6) | ALPHABET.indexOf(ch);
    bits += 6;
    if (bits >= 8) {
      bits -= 8;
      out[at++] = (acc >> bits) & 255;
    }
  }
  return out;
};

export interface EnvelopeKey {
  kid: string;
  publicKey: Uint8Array;
}

export interface Call {
  m: string;
  p: string;
  h?: Record<string, string>;
  b?: unknown;
}

export interface Inner {
  s: number;
  b?: unknown;
  x?: string;
  c?: string | null;
  r?: string;
}

export interface SealOptions {
  now: number;
  random?: (length: number) => Uint8Array;
  privateKey?: Uint8Array;
  iv?: Uint8Array;
  nonce?: string;
}

export const secureRandom = (): ((length: number) => Uint8Array) | null => {
  const c = (globalThis as { crypto?: { getRandomValues?: <T extends Uint8Array>(a: T) => T } }).crypto;
  return c?.getRandomValues ? (length) => c.getRandomValues!(new Uint8Array(length)) : null;
};

export const bucketFor = (length: number): number => {
  let size = 256;
  while (size < length) size *= 2;
  return size;
};

const pad = (data: Uint8Array): Uint8Array => {
  const out = new Uint8Array(bucketFor(data.length + 4));
  new DataView(out.buffer).setUint32(0, data.length);
  out.set(data, 4);
  return out;
};

const unpad = (data: Uint8Array): Uint8Array => {
  const length = new DataView(data.buffer, data.byteOffset).getUint32(0);
  return data.subarray(4, 4 + length);
};

const derive = (secret: Uint8Array, kid: string, direction: string): Uint8Array => hkdf(sha256, secret, text.encode(LABEL), text.encode(`${kid}|${direction}`), 32);

/** Seals one call for the server with a fresh key; the reply opens only with the same call's key. */
export const sealCall = (key: EnvelopeKey, call: Call, options: SealOptions) => {
  const random = options.random ?? secureRandom();
  if (!random) throw new Error('no_secure_random');
  const priv = options.privateKey ?? p256.utils.randomSecretKey(random(48));
  const epk = toBase64(p256.getPublicKey(priv, false));
  const secret = p256.getSharedSecret(priv, key.publicKey, true).slice(1);
  const nonce = options.nonce ?? toBase64(random(12));
  const plain = text.encode(JSON.stringify({ m: call.m, p: call.p, ...(call.h && Object.keys(call.h).length > 0 ? { h: call.h } : {}), ...(call.b !== undefined ? { b: call.b } : {}), t: options.now, n: nonce }));
  const iv = options.iv ?? random(12);
  const ct = gcm(derive(secret, key.kid, 'req'), iv, text.encode(`${LABEL}|req|${key.kid}|${epk}`)).encrypt(pad(plain));
  const envelope = { v: 1, kid: key.kid, epk, iv: toBase64(iv), ct: toBase64(ct) };
  const open = (reply: { iv: string; ct: string }): Inner => {
    const clear = gcm(derive(secret, key.kid, 'res'), fromBase64(reply.iv), text.encode(`${LABEL}|res|${key.kid}|${epk}|${nonce}`)).decrypt(fromBase64(reply.ct));
    return JSON.parse(utf8.decode(unpad(clear))) as Inner;
  };
  return { envelope, open, tagLength: TAG };
};

/** A sealed live socket: say hello with a fresh key, then seal each frame under a key for its direction. */
export const openStreamSession = (key: EnvelopeKey, options: { privateKey?: Uint8Array; random?: (length: number) => Uint8Array } = {}) => {
  const random = options.random ?? secureRandom();
  if (!random) throw new Error('no_secure_random');
  const priv = options.privateKey ?? p256.utils.randomSecretKey(random(48));
  const epk = toBase64(p256.getPublicKey(priv, false));
  const secret = p256.getSharedSecret(priv, key.publicKey, true).slice(1);
  const up = derive(secret, key.kid, 'ws-up');
  const down = derive(secret, key.kid, 'ws-down');
  const iv = (n: number) => {
    const out = new Uint8Array(12);
    new DataView(out.buffer).setBigUint64(4, BigInt(n));
    return out;
  };
  let sent = 0;
  let received = 0;
  return {
    hello: { t: 'hello', v: 1, kid: key.kid, epk },
    seal: (message: string): string => {
      const n = sent++;
      return toBase64(gcm(up, iv(n), text.encode(`${LABEL}|ws-up|${key.kid}|${epk}|${n}`)).encrypt(pad(text.encode(message))));
    },
    open: (frame: string): string => {
      const n = received++;
      return utf8.decode(unpad(gcm(down, iv(n), text.encode(`${LABEL}|ws-down|${key.kid}|${epk}|${n}`)).decrypt(fromBase64(frame))));
    },
  };
};
