import test from 'node:test';
import assert from 'node:assert/strict';
import { FtEngage, MemoryStorage } from '../src/index.ts';

const syncAnswer = (done: Record<string, unknown>, stopped: unknown = null) =>
  JSON.stringify({ data: { sync: { done: { register: false, logout: false, identify: false, consents: 0, issues: 0, events: false, ...done }, stopped, inApp: null } } });

const rig = async (answer: (input: any) => { status: number; text?: string }) => {
  const calls: Array<{ path: string; body: any }> = [];
  const engage = await FtEngage.init({
    publicKey: 'pk_test_abc',
    endpoint: 'https://api.example.com',
    platform: 'web',
    storage: new MemoryStorage(),
    flushIntervalMs: null,
    timezone: 'Africa/Lagos',
    inApp: false,
    fetch: async (url, init) => {
      const path = new URL(url).pathname;
      const body = JSON.parse(init.body ?? '{}');
      calls.push({ path, body });
      if (path !== '/v1/graphql') return { status: 200 };
      const out = answer(body.variables.input);
      return { status: out.status, text: async () => out.text ?? '' };
    },
  });
  return { engage, calls, paths: () => calls.map((c) => c.path) };
};

test('a flush is one Sync request carrying registration, identity and events', async () => {
  const r = await rig((input) => ({ status: 200, text: syncAnswer({ register: !!input.register, identify: !!input.identify, events: !!input.events }) }));
  await r.engage.identify('ada', { email: 'ada@example.com' });
  r.engage.track('transfer.sent', { method: 'bank' });
  await r.engage.flush(true);
  assert.deepEqual([...new Set(r.paths())], ['/v1/graphql'], 'no REST calls');
  const sent = r.calls.at(-1)!.body;
  assert.equal(sent.id, 'Sync.v1');
  assert.equal(sent.query, undefined, 'no query text from the device');
  const named = r.calls.flatMap((c) => c.body.variables.input.events?.events ?? []).map((e: any) => e.name);
  assert.ok(named.includes('transfer.sent'));
  const before = r.calls.length;
  await r.engage.flush(true);
  assert.equal(r.calls.length, before, 'nothing left to send');
});

test('when Sync stops at events, earlier steps are dropped and the events are kept for the retry', async () => {
  let fail = true;
  const r = await rig((input) => (fail && input.events
    ? { status: 200, text: syncAnswer({ register: !!input.register }, { step: 'events', status: 429 }) }
    : { status: 200, text: syncAnswer({ register: !!input.register, events: !!input.events }) }));
  r.engage.track('cart.viewed');
  await r.engage.flush(true);
  fail = false;
  await r.engage.flush(true);
  const last = r.calls.at(-1)!.body.variables.input;
  assert.equal(last.register, undefined, 'registration was not sent twice');
  assert.ok(last.events.events.some((e: any) => e.name === 'cart.viewed'), 'the events were retried');
});

test('a server without Sync gets the REST calls, once, and the SDK stops trying Sync', async () => {
  const r = await rig(() => ({ status: 404 }));
  r.engage.track('app.opened');
  await r.engage.flush(true);
  r.engage.track('cart.viewed');
  await r.engage.flush(true);
  assert.equal(r.paths().filter((p) => p === '/v1/graphql').length, 1);
  assert.ok(r.paths().includes('/v1/register'));
  assert.ok(r.paths().includes('/v1/events'));
});
