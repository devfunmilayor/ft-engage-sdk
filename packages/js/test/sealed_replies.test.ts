import test from 'node:test';
import assert from 'node:assert/strict';
import { createECDH } from 'node:crypto';
import { isSealed, sealedFetch } from '../src/sealed_fetch.ts';
import type { SealFetch } from '../src/sealed_fetch.ts';
import { liveKey, sealedSocket } from '../src/sealed_socket.ts';
import { FtEngageChat } from '../src/chat/engine.ts';
import type { Socket } from '../src/live_link.ts';

const point = () => {
  const e = createECDH('prime256v1');
  e.generateKeys();
  return e.getPublicKey().toString('base64');
};
const served = point();

/** A server with one key (or none) that answers every other call with a fixed, unsealed reply. */
const server = (reply: { status: number; body: string }, keyStatus = 200) => {
  const log: string[] = [];
  const fetch: SealFetch = async (url, init) => {
    const path = new URL(url).pathname;
    log.push(`${init.method} ${path}`);
    if (path === '/v1/envelope/key') return { status: keyStatus, text: async () => JSON.stringify({ kid: 'k', publicKey: served }) };
    return { status: reply.status, text: async () => reply.body };
  };
  return { log, fetch };
};
const post = { method: 'POST', headers: {}, body: '{}' };
const url = 'https://api.example/v1/events';

test('a success that is not sealed is refused', async () => {
  for (const reply of [{ status: 200, body: '{"ok":true}' }, { status: 202, body: '{"accepted":1}' }, { status: 200, body: '<html>sign in</html>' }, { status: 200, body: '' }, { status: 200, body: 'null' }]) {
    await assert.rejects(sealedFetch('https://api.example', server(reply).fetch)(url, post), /unsealed_reply/);
  }
});

test('an unsealed error still arrives with its status, JSON or not', async () => {
  for (const reply of [{ status: 502, body: '<html>bad gateway</html>' }, { status: 429, body: '{"error":"rate_limited"}' }, { status: 404, body: '{"error":"not_found"}' }]) {
    const res = await sealedFetch('https://api.example', server(reply).fetch)(url, post);
    assert.equal(res.status, reply.status);
    assert.equal(await res.text!(), reply.body);
  }
});

test('when sealing is required a missing key fails the call and is asked for again', async () => {
  const s = server({ status: 200, body: '{}' }, 404);
  const send = sealedFetch('https://api.example', s.fetch, undefined, { requireSealed: true });
  await assert.rejects(send(url, post), /envelope_required/);
  await assert.rejects(send(url, post), /envelope_required/);
  assert.deepEqual(s.log, ['GET /v1/envelope/key', 'GET /v1/envelope/key']);
});

test('a key that is not pinned sends nothing, and a pin alone forbids plain', async () => {
  const other = server({ status: 500, body: '{}' });
  await assert.rejects(sealedFetch('https://api.example', other.fetch, undefined, { pinnedServerKeys: [point()] })(url, post), /envelope_key_not_pinned/);
  assert.deepEqual(other.log, ['GET /v1/envelope/key']);
  const gone = server({ status: 200, body: '{}' }, 404);
  await assert.rejects(sealedFetch('https://api.example', gone.fetch, undefined, { pinnedServerKeys: [served] })(url, post), /envelope_required/);
  const right = server({ status: 500, body: '{}' });
  assert.equal((await sealedFetch('https://api.example', right.fetch, undefined, { pinnedServerKeys: [point(), served] })(url, post)).status, 500);
  assert.deepEqual(right.log, ['GET /v1/envelope/key', 'POST /v1/x']);
});

test('the chat seals a custom fetch when required, and never seals twice', async () => {
  const s = server({ status: 500, body: '{}' });
  await FtEngageChat.start({ chatKey: 'ck', endpoint: 'https://api.example', fetch: s.fetch as never, requireSealed: true });
  await new Promise((r) => setTimeout(r, 20));
  assert.ok(s.log.includes('POST /v1/x'));
  assert.ok(s.log.every((l) => l === 'GET /v1/envelope/key' || l === 'POST /v1/x'), s.log.join());
  assert.equal(isSealed(sealedFetch('https://api.example', s.fetch)), true);
  assert.equal(isSealed(s.fetch), false);
});

class Fake implements Socket {
  sent: string[] = [];
  closed = false;
  onopen: (() => void) | null = null;
  onmessage: ((e: { data: unknown }) => void) | null = null;
  onclose: (() => void) | null = null;
  send(data: string) {
    this.sent.push(data);
  }
  close() {
    this.closed = true;
  }
}
const settle = () => new Promise((r) => setTimeout(r, 10));

test('the socket key obeys the policy, even when already cached', async () => {
  const none = async () => ({ status: 404, text: async () => '{}' });
  assert.equal(await liveKey('wss://none.example/v1/graphql/ws', none), null);
  await assert.rejects(liveKey('wss://none.example/v1/graphql/ws', none, { requireSealed: true }), /envelope_required/);
  const one = async () => ({ status: 200, text: async () => JSON.stringify({ kid: 'k', publicKey: served }) });
  assert.ok(await liveKey('wss://one.example/v1/graphql/ws', one));
  assert.ok(await liveKey('wss://one.example/v1/graphql/ws', one, { pinnedServerKeys: [served] }));
  await assert.rejects(liveKey('wss://one.example/v1/graphql/ws', one, { pinnedServerKeys: [point()] }), /envelope_key_not_pinned/);
});

test('a required socket closes instead of running plain', async () => {
  const inner = new Fake();
  let opened = false;
  const out = sealedSocket(inner, async () => null, undefined, true);
  out.onopen = () => (opened = true);
  inner.onopen!();
  await settle();
  assert.equal(inner.closed, true);
  assert.equal(opened, false);
});

test('frames that arrive before the hello are not delivered', async () => {
  const inner = new Fake();
  const got: unknown[] = [];
  const out = sealedSocket(inner, () => new Promise(() => undefined));
  out.onmessage = (e) => got.push(e.data);
  inner.onopen!();
  inner.onmessage!({ data: '{"type":"next"}' });
  assert.deepEqual(got, []);
});
