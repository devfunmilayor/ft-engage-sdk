import test from 'node:test';
import assert from 'node:assert/strict';
import { FtEngage, MemoryStorage, pushSend } from '../src/index.ts';
import { handlePushClicks } from '../src/sw.ts';

const rig = async (storage: MemoryStorage) => {
  const calls: Array<{ path: string; body: any }> = [];
  const engage = await FtEngage.init({
    publicKey: 'pk_test_abc',
    endpoint: 'https://api.example.com',
    platform: 'web',
    storage,
    flushIntervalMs: null,
    timezone: 'Africa/Lagos',
    fetch: async (url, init) => {
      calls.push({ path: new URL(url).pathname, body: JSON.parse(init.body ?? '{}') });
      return { status: 200 };
    },
  });
  return { engage, calls, registers: () => calls.filter((c) => c.path === '/v1/register').map((c) => c.body) };
};

test('push is kept and sent with every registration, so a restart never resets it', async () => {
  const storage = new MemoryStorage();
  const first = await rig(storage);
  await first.engage.setPush('granted', 'fcm_web_token_for_browser_01');
  assert.deepEqual([first.registers().at(-1).pushStatus, first.registers().at(-1).pushToken], ['granted', 'fcm_web_token_for_browser_01']);
  const again = await rig(storage);
  await again.engage.flush(true);
  assert.equal(again.registers().length, 0, 'an unchanged registration is not sent again');
  await again.engage.forget();
  await again.engage.flush(true);
  assert.equal(again.registers().at(-1).pushStatus, 'granted');
});

test('a call without a token keeps it unless denied, and it is sent only while granted', async () => {
  const r = await rig(new MemoryStorage());
  const token = 'fcm_web_token_for_browser_01';
  const last = () => r.registers().at(-1);
  await r.engage.setPush('unknown', token);
  assert.equal(last().pushToken, undefined);
  await r.engage.setPush('granted');
  assert.equal(last().pushToken, token);
  await Promise.all([r.engage.setPush('granted', token), r.engage.setPush('granted', 'short')]);
  assert.equal(last().pushToken, token);
  await r.engage.setPush('denied');
  await r.engage.setPush('granted');
  assert.deepEqual([last().pushStatus, last().pushToken], ['granted', undefined]);
});

test('receipts and opens are reported once, for our sends only', async () => {
  const r = await rig(new MemoryStorage());
  r.engage.pushReceived({ stepId: 'step_1' });
  r.engage.pushOpened({ stepId: 'step_1' });
  r.engage.pushOpened({ stepId: 'step_1' });
  r.engage.pushOpened({ stepId: 'step_2', probe: '1' });
  await r.engage.flush(true);
  const events = r.calls.filter((c) => c.path === '/v1/events').flatMap((c) => c.body.events);
  assert.deepEqual(events.filter((e: any) => e.name.startsWith('push.')).map((e: any) => [e.name, e.props.send]), [['push.received', 'step_1'], ['push.opened', 'step_1']]);
  assert.equal(pushSend({ stepId: 'x'.repeat(65) }), null);
});

test('the service worker opens the app with the send in the address', async () => {
  let listener: ((e: any) => void) | null = null;
  const opened: string[] = [];
  handlePushClicks({ addEventListener: (_t, fn) => (listener = fn), clients: { openWindow: async (u) => opened.push(u) }, location: { origin: 'https://app.example.com' } }, { url: '/inbox' });
  let closed = false;
  const waits: Promise<unknown>[] = [];
  listener!({ notification: { data: { FCM_MSG: { data: { stepId: 'step_9' } } }, close: () => (closed = true) }, waitUntil: (p: Promise<unknown>) => waits.push(p) });
  listener!({ notification: { data: { other: 1 }, close: () => undefined }, waitUntil: (p: Promise<unknown>) => waits.push(p) });
  await Promise.all(waits);
  assert.equal(closed, true);
  assert.deepEqual(opened, ['https://app.example.com/inbox?ft_push=step_9']);
});
