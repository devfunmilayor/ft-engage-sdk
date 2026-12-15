import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { bucketFor, fromBase64, sealCall, toBase64 } from '../src/envelope.ts';

const v = JSON.parse(readFileSync(new URL('./fixtures/envelope_vector.json', import.meta.url), 'utf8'));
const key = { kid: v.kid as string, publicKey: fromBase64(v.serverPublicKey) };

test('the SDK seals a call to exactly the bytes the server code makes, and opens its reply', () => {
  const sealed = sealCall(key, { m: v.call.m, p: v.call.p, h: v.call.h }, { now: v.call.t, privateKey: fromBase64(v.ephemeralPrivate), iv: fromBase64(v.iv), nonce: v.nonce });
  assert.deepEqual(sealed.envelope, v.request);
  assert.deepEqual(sealed.open(v.reply), v.answer);
});

test('a fresh call differs every time, is padded to a bucket, and a tampered reply is refused', () => {
  const a = sealCall(key, { m: 'GET', p: '/v1/me' }, { now: 1 });
  const b = sealCall(key, { m: 'GET', p: '/v1/me' }, { now: 1 });
  assert.notEqual(a.envelope.epk, b.envelope.epk);
  assert.notEqual(a.envelope.ct, b.envelope.ct);
  assert.equal(fromBase64(a.envelope.ct).length, 256 + 16);
  assert.throws(() => a.open(v.reply));
  assert.equal(bucketFor(257), 512);
  assert.equal(bucketFor(5000), 8192);
});

test('base64 round trips every length', () => {
  for (let n = 0; n < 40; n++) {
    const bytes = Uint8Array.from({ length: n }, (_, i) => (i * 37 + n) & 255);
    assert.equal(toBase64(bytes), Buffer.from(bytes).toString('base64'));
    assert.deepEqual(fromBase64(toBase64(bytes)), bytes);
  }
});
