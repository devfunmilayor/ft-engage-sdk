import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { sealCall } from '../src/envelope.ts';

const v = JSON.parse(readFileSync(new URL('./fixtures/envelope_vector.json', import.meta.url), 'utf8'));

test('the Node SDK seals a call to exactly the bytes the server code makes, and opens its reply', () => {
  const key = { kid: v.kid as string, publicKey: Buffer.from(v.serverPublicKey, 'base64') };
  const sealed = sealCall(key, { m: v.call.m, p: v.call.p, h: v.call.h }, { now: v.call.t, privateKey: Buffer.from(v.ephemeralPrivate, 'base64'), iv: Buffer.from(v.iv, 'base64'), nonce: v.nonce });
  assert.deepEqual(sealed.envelope, v.request);
  assert.deepEqual(sealed.open(v.reply), v.answer);
});
