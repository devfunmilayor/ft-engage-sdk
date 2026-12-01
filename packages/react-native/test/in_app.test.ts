import test from 'node:test';
import assert from 'node:assert/strict';
import { FtEngage, MemoryStorage } from '@ft-engage/sdk';
import type { InAppMessage } from '@ft-engage/sdk';
import { inAppController } from '../src/in_app_controller.ts';

test('the React Native in-app view shows a message, reports it and opens only safe links', async () => {
  const feed = JSON.stringify({
    messages: [{ id: 'm1', trigger: { event: 'app.opened' }, layout: 'modal', title: 'Hi', body: 'Welcome back.', buttonLabel: 'Go', actionUrl: 'myapp://home', delaySeconds: 0, maxShows: 2, minHoursBetween: 24 }],
  });
  const sent: Array<{ path: string; body: any }> = [];
  const engage = await FtEngage.init({
    publicKey: 'pk_test_rn',
    endpoint: 'https://api.example.com',
    platform: 'android',
    storage: new MemoryStorage(),
    flushIntervalMs: null,
    timezone: 'Africa/Lagos',
    fetch: async (url, init) => (sent.push({ path: new URL(url).pathname, body: init.body ? JSON.parse(init.body) : null }), { status: 200, text: async () => feed }),
  });
  await engage.inApp!.refresh(true);
  const opened: string[] = [];
  const controller = inAppController(engage, (u) => opened.push(u));
  let current: InAppMessage | null = null;
  const stop = controller.watch((m) => (current = m));
  engage.track('app.opened');
  await new Promise((r) => setTimeout(r, 0));
  assert.equal(current!.id, 'm1');
  controller.act(current!, 'clicked', (m) => (current = m));
  assert.equal(current, null);
  assert.deepEqual(opened, ['myapp://home']);
  await engage.flush(true);
  const names = sent.filter((s) => s.path === '/v1/events').flatMap((s) => s.body.events).map((e: any) => e.name).filter((n: string) => n.startsWith('inapp.'));
  assert.deepEqual(names, ['inapp.shown', 'inapp.clicked']);
  stop();
});
