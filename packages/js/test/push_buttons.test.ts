import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { pushButtons, pushTarget } from '../src/push.ts';

const fixture = JSON.parse(readFileSync(new URL('../../contracts/fixtures/conformance/push_buttons.json', import.meta.url), 'utf8'));

for (const c of fixture.cases) {
  test(`push buttons: ${c.name}`, () => {
    assert.deepEqual(pushButtons(c.data), c.buttons);
    for (const [button, link] of Object.entries(c.tapped)) assert.equal(pushTarget(c.data, button), link, button);
  });
}

test('a tapped notification button opens its own link, adds the button to the address, and is reported', async () => {
  const { handlePushClicks } = await import('../src/sw.ts');
  let listener: ((event: { notification: { data?: unknown; close(): void }; action?: string; waitUntil(p: Promise<unknown>): void }) => void) | undefined;
  const opened: string[] = [];
  handlePushClicks({ addEventListener: (_t, fn) => (listener = fn), clients: { openWindow: async (u) => opened.push(u) }, location: { origin: 'https://app.example.com' } });
  const data = { stepId: 's9', deepLink: '/home', buttons: JSON.stringify([{ id: 'pay', label: 'Pay', link: '/pay' }]) };
  listener!({ notification: { data, close: () => undefined }, action: 'pay', waitUntil: () => undefined });
  listener!({ notification: { data, close: () => undefined }, action: '', waitUntil: () => undefined });
  assert.deepEqual(opened, ['https://app.example.com/pay?ft_push=s9&ft_button=pay', 'https://app.example.com/home?ft_push=s9']);
  const { FtEngage, MemoryStorage } = await import('../src/index.ts');
  const calls: Array<{ path: string; body: any }> = [];
  const client = await FtEngage.init({
    publicKey: 'pk_test_abc',
    endpoint: 'https://api.example.com',
    platform: 'android',
    pushButtons: true,
    storage: new MemoryStorage(),
    flushIntervalMs: null,
    timezone: 'Africa/Lagos',
    fetch: async (url, init) => {
      calls.push({ path: new URL(url).pathname, body: JSON.parse(init.body ?? '{}') });
      return { status: 200 };
    },
  });
  assert.equal(client.pushOpened(data, 'pay'), '/pay');
  await client.flush(true);
  assert.equal(calls.find((c) => c.path === '/v1/register')?.body.pushButtons, true);
  const events = calls.filter((c) => c.path === '/v1/events').flatMap((c) => c.body.events);
  assert.deepEqual(events.find((e: any) => e.name === 'push.opened').props, { send: 's9', button: 'pay' });
});
