import test from 'node:test';
import assert from 'node:assert/strict';
import { FtEngage, MemoryStorage } from '@ft-engage/sdk';
import { chatOf, trackPush } from '../src/push.ts';

test('React Native push reports permission, token, receipts and the opening notification', async () => {
  const sent: Array<{ path: string; body: any }> = [];
  const engage = await FtEngage.init({
    publicKey: 'pk_test_rn',
    endpoint: 'https://api.example.com',
    platform: 'android',
    storage: new MemoryStorage(),
    flushIntervalMs: null,
    timezone: 'Africa/Lagos',
    fetch: async (url, init) => (sent.push({ path: new URL(url).pathname, body: JSON.parse(init.body ?? '{}') }), { status: 200 }),
  });
  const listeners: Record<string, (v: any) => void> = {};
  let stopped = 0;
  const stop = await trackPush(engage, {
    hasPermission: async () => 1,
    getToken: async () => 'fcm_rn_token_for_device_0001',
    onTokenRefresh: (fn) => ((listeners.token = fn), () => stopped++),
    onMessage: (fn) => ((listeners.message = fn), () => stopped++),
    onNotificationOpenedApp: (fn) => ((listeners.opened = fn), () => stopped++),
    getInitialNotification: async () => ({ data: { stepId: 'step_launch' } }),
  });
  listeners.message!({ data: { stepId: 'step_1' } });
  listeners.opened!({ data: { stepId: 'step_1' } });
  await engage.flush(true);
  const register = sent.filter((s) => s.path === '/v1/register').at(-1)!.body;
  assert.deepEqual([register.pushStatus, register.pushToken], ['granted', 'fcm_rn_token_for_device_0001']);
  const events = sent.filter((s) => s.path === '/v1/events').flatMap((s) => s.body.events).map((e: any) => [e.name, e.props.send]);
  assert.deepEqual(events.filter((e: any[]) => String(e[0]).startsWith('push.')), [['push.opened', 'step_launch'], ['push.received', 'step_1'], ['push.opened', 'step_1']]);
  stop();
  assert.equal(stopped, 3);
});

test('a tapped notification with a deep link hands it to the app', async () => {
  const engage = await FtEngage.init({ publicKey: 'pk_test_rn', endpoint: 'https://api.example.com', platform: 'android', storage: new MemoryStorage(), flushIntervalMs: null, fetch: async () => ({ status: 200 }) });
  const listeners: Record<string, (v: any) => void> = {};
  const links: string[] = [];
  await trackPush(
    engage,
    {
      hasPermission: async () => 1,
      getToken: async () => 'fcm_rn_token_for_device_0002',
      onTokenRefresh: () => () => undefined,
      onMessage: () => () => undefined,
      onNotificationOpenedApp: (fn) => ((listeners.opened = fn), () => undefined),
      getInitialNotification: async () => ({ data: { stepId: 'step_a', deepLink: 'kudi://cards' } }),
    },
    { onLink: (l) => links.push(l) },
  );
  listeners.opened!({ data: { stepId: 'step_b', deepLink: 'kudi://transfers' } });
  listeners.opened!({ data: { stepId: 'step_c' } });
  assert.deepEqual(links, ['kudi://cards', 'kudi://transfers']);
});

test('a tapped support chat reply opens the chat instead of a link', async () => {
  const engage = await FtEngage.init({ publicKey: 'pk_test_rn', endpoint: 'https://api.example.com', platform: 'android', storage: new MemoryStorage(), flushIntervalMs: null, fetch: async () => ({ status: 200 }) });
  const listeners: Record<string, (v: any) => void> = {};
  const links: string[] = [];
  const chats: string[] = [];
  await trackPush(
    engage,
    {
      hasPermission: async () => 1,
      getToken: async () => 'fcm_rn_token_for_device_0003',
      onTokenRefresh: () => () => undefined,
      onMessage: () => () => undefined,
      onNotificationOpenedApp: (fn) => ((listeners.opened = fn), () => undefined),
      getInitialNotification: async () => null,
    },
    { onLink: (l) => links.push(l), onChat: (c) => chats.push(c) },
  );
  const id = '0b5d2f6a-1c2d-4e3f-9a0b-1c2d3e4f5a6b';
  listeners.opened!({ data: { stepId: 'chat:x', ftengage_type: 'chat', conversationId: id, deepLink: 'kudi://x' } });
  assert.deepEqual(chats, [id]);
  assert.deepEqual(links, []);
  assert.equal(chatOf({ ftengage_type: 'chat', conversationId: 'nope' }), null);
});
