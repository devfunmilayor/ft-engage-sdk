import { createCipheriv, createDecipheriv, createECDH, hkdfSync, randomBytes } from 'node:crypto';

const LABEL = 'ft-engage-envelope-v1';
const TAG = 16;

export interface EnvelopeKey {
  kid: string;
  publicKey: Buffer;
}

export interface Call {
  m: string;
  p: string;
  h?: Record<string, string>;
  b?: unknown;
}

export interface SealOptions {
  now: number;
  privateKey?: Buffer;
  iv?: Buffer;
  nonce?: string;
}

const bucket = (n: number): number => {
  let size = 256;
  while (size < n) size *= 2;
  return size;
};

const pad = (data: Buffer): Buffer => {
  const out = Buffer.alloc(bucket(data.length + 4));
  out.writeUInt32BE(data.length, 0);
  data.copy(out, 4);
  return out;
};

const derive = (secret: Buffer, kid: string, direction: string): Buffer => Buffer.from(hkdfSync('sha256', secret, Buffer.from(LABEL), Buffer.from(`${kid}|${direction}`), 32));

/** Seals one call for the server with a fresh key; the reply opens only with the same call's key. */
export const sealCall = (key: EnvelopeKey, call: Call, options: SealOptions) => {
  const eph = createECDH('prime256v1');
  if (options.privateKey) eph.setPrivateKey(options.privateKey);
  else eph.generateKeys();
  const epk = eph.getPublicKey().toString('base64');
  const secret = eph.computeSecret(key.publicKey);
  const nonce = options.nonce ?? randomBytes(12).toString('base64');
  const plain = Buffer.from(JSON.stringify({ m: call.m, p: call.p, h: call.h && Object.keys(call.h).length > 0 ? call.h : undefined, b: call.b, t: options.now, n: nonce }));
  const iv = options.iv ?? randomBytes(12);
  const cipher = createCipheriv('aes-256-gcm', derive(secret, key.kid, 'req'), iv);
  cipher.setAAD(Buffer.from(`${LABEL}|req|${key.kid}|${epk}`));
  const ct = Buffer.concat([cipher.update(pad(plain)), cipher.final(), cipher.getAuthTag()]);
  const envelope = { v: 1, kid: key.kid, epk, iv: iv.toString('base64'), ct: ct.toString('base64') };
  const open = (reply: { iv: string; ct: string }): { s: number; b?: unknown; x?: string } => {
    const raw = Buffer.from(reply.ct, 'base64');
    const d = createDecipheriv('aes-256-gcm', derive(secret, key.kid, 'res'), Buffer.from(reply.iv, 'base64'));
    d.setAAD(Buffer.from(`${LABEL}|res|${key.kid}|${epk}|${nonce}`));
    d.setAuthTag(raw.subarray(raw.length - TAG));
    const out = Buffer.concat([d.update(raw.subarray(0, raw.length - TAG)), d.final()]);
    return JSON.parse(out.subarray(4, 4 + out.readUInt32BE(0)).toString('utf8')) as { s: number; b?: unknown; x?: string };
  };
  return { envelope, open };
};
