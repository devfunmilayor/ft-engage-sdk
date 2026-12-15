import test from 'node:test';
import assert from 'node:assert/strict';
import { createCipheriv, createDecipheriv, createECDH, hkdfSync, randomBytes } from 'node:crypto';
import { sealedFetch } from '../src/sealed_fetch.ts';
import type { SealFetch } from '../src/sealed_fetch.ts';

const LABEL = 'ft-engage-envelope-v1';
const server = createECDH('prime256v1');
server.generateKeys();
const kid = 'testkey000000001';
const derive = (secret: Buffer, dir: string) => Buffer.from(hkdfSync('sha256', secret, Buffer.from(LABEL), Buffer.from(`${kid}|${dir}`), 32));
const pad = (b: Buffer) => {
  let n = 256;
  while (n < b.length + 4) n *= 2;
  const out = Buffer.alloc(n);
  out.writeUInt32BE(b.length, 0);
  b.copy(out, 4);
  return out;
};

const fakeServer = (log: { wire: string[]; inner: any[] }, mode: { key: number; replies?: Array<{ status: number; body: any }> } = { key: 200 }): SealFetch => async (url, init) => {
  log.wire.push(`${init.method} ${new URL(url).pathname}`);
  const path = new URL(url).pathname;
  if (path === '/v1/envelope/key') {
    return mode.key === 200 ? { status: 200, text: async () => JSON.stringify({ kid, publicKey: server.getPublicKey().toString('base64'), now: Date.now() + 5000 }) } : { status: mode.key, text: async () => '{}' };
  }
  if (path !== '/v1/x') {
    log.inner.push({ plain: true, path, init });
    return { status: 202, text: async () => '{"ok":true}' };
  }
  const sealed = JSON.parse(init.body!) as { epk: string; iv: string; ct: string };
  const secret = server.computeSecret(Buffer.from(sealed.epk, 'base64'));
  const raw = Buffer.from(sealed.ct, 'base64');
  const d = createDecipheriv('aes-256-gcm', derive(secret, 'req'), Buffer.from(sealed.iv, 'base64'));
  d.setAAD(Buffer.from(`${LABEL}|req|${kid}|${sealed.epk}`));
  d.setAuthTag(raw.subarray(raw.length - 16));
  const clear = Buffer.concat([d.update(raw.subarray(0, raw.length - 16)), d.final()]);
  const inner = JSON.parse(clear.subarray(4, 4 + clear.readUInt32BE(0)).toString('utf8'));
  log.inner.push(inner);
  const planned = mode.replies?.shift();
  if (planned && planned.status !== 200) return { status: planned.status, text: async () => JSON.stringify(planned.body) };
  const iv = randomBytes(12);
  const c = createCipheriv('aes-256-gcm', derive(secret, 'res'), iv);
  c.setAAD(Buffer.from(`${LABEL}|res|${kid}|${sealed.epk}|${inner.n}`));
  const ct = Buffer.concat([c.update(pad(Buffer.from(JSON.stringify({ s: 202, b: { accepted: 1 } })))), c.final(), c.getAuthTag()]);
  return { status: 200, text: async () => JSON.stringify({ v: 1, iv: iv.toString('base64'), ct: ct.toString('base64') }) };
};

test('calls to the API go sealed to one endpoint, with path, token and body inside, and the real answer comes back', async () => {
  const log = { wire: [] as string[], inner: [] as any[] };
  const send = sealedFetch('https://api.example/', fakeServer(log));
  const res = await send('https://api.example/v1/events?x=1', { method: 'POST', headers: { authorization: 'Bearer pk_test_abc', 'content-type': 'application/json', 'x-engage-app': 'app1' }, body: JSON.stringify({ events: [{ name: 'open' }] }) });
  assert.equal(res.status, 202);
  assert.deepEqual(JSON.parse(await res.text!()), { accepted: 1 });
  assert.deepEqual(log.wire, ['GET /v1/envelope/key', 'POST /v1/x']);
  const inner = log.inner[0];
  assert.equal(inner.m, 'POST');
  assert.equal(inner.p, '/v1/events?x=1');
  assert.deepEqual(inner.h, { authorization: 'Bearer pk_test_abc', 'x-engage-app': 'app1' });
  assert.deepEqual(inner.b, { events: [{ name: 'open' }] });
  assert.ok(Math.abs(inner.t - (Date.now() + 5000)) < 2000, 'uses the server clock');
  await send('https://api.example/v1/inbox', { method: 'GET', headers: { authorization: 'Bearer pk_test_abc' } });
  assert.equal(log.wire.filter((w) => w === 'GET /v1/envelope/key').length, 1, 'the key is fetched once');
});

test('without a server key it carries on in plain, and a key that cannot be fetched fails the call instead of leaking it', async () => {
  const plain = { wire: [] as string[], inner: [] as any[] };
  const off = sealedFetch('https://api.example', fakeServer(plain, { key: 404 }));
  assert.equal((await off('https://api.example/v1/events', { method: 'POST', headers: {}, body: '{}' })).status, 202);
  assert.equal(plain.inner[0].plain, true);
  const down = { wire: [] as string[], inner: [] as any[] };
  const broken = sealedFetch('https://api.example', fakeServer(down, { key: 503 }));
  await assert.rejects(broken('https://api.example/v1/events', { method: 'POST', headers: {}, body: '{}' }), /envelope_key_unavailable/);
  assert.equal(down.inner.length, 0, 'nothing was sent');
});

test('a refused envelope fetches the key again and tries once more; other hosts are untouched', async () => {
  const log = { wire: [] as string[], inner: [] as any[] };
  const send = sealedFetch('https://api.example', fakeServer(log, { key: 200, replies: [{ status: 400, body: { error: 'stale_request' } }] }));
  assert.equal((await send('https://api.example/v1/me', { method: 'GET', headers: {} })).status, 202);
  assert.deepEqual(log.wire, ['GET /v1/envelope/key', 'POST /v1/x', 'GET /v1/envelope/key', 'POST /v1/x']);
  await send('https://elsewhere.example/thing', { method: 'GET', headers: {} });
  assert.equal(log.inner.at(-1).plain, true);
});
