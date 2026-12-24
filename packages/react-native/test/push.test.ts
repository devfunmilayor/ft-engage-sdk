import test from 'node:test';
import assert from 'node:assert/strict';
import { FtEngage, MemoryStorage } from '@ft-engage/sdk';
import { inAppController } from '../src/in_app_controller.ts';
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

test('permission granted later is reported when the app returns to the front or a prompt is answered', async () => {
  const registers: any[] = [];
  const engage = await FtEngage.init({
    publicKey: 'pk_test_rn',
    endpoint: 'https://api.example.com',
    platform: 'ios',
    storage: new MemoryStorage(),
    flushIntervalMs: null,
    fetch: async (url, init) => (new URL(url).pathname === '/v1/register' && registers.push(JSON.parse(init.body ?? '{}')), { status: 200 }),
  });
  let permission = 0;
  let apnsReady = false;
  let change: ((state: string) => void) | null = null;
  let removed = 0;
  const stop = await trackPush(
    engage,
    {
      hasPermission: async () => permission,
      getToken: async () => {
        if (!apnsReady) throw new Error('apns-token-not-set');
        return 'fcm_rn_token_for_device_0004';
      },
      onTokenRefresh: () => () => undefined,
      onMessage: () => () => undefined,
      onNotificationOpenedApp: () => () => undefined,
      getInitialNotification: async () => null,
    },
    { appState: { addEventListener: (_type, fn) => ((change = fn), { remove: () => void removed++ }) } },
  );
  const settle = () => new Promise((resolve) => setTimeout(resolve, 10));
  const last = () => [registers.at(-1).pushStatus, registers.at(-1).pushToken];
  assert.deepEqual(last(), ['denied', undefined]);

  permission = 1;
  change!('active');
  await settle();
  assert.deepEqual(last(), ['granted', undefined]);

  apnsReady = true;
  await inAppController(engage, () => undefined, { onRequestPush: () => undefined }).press(
    { id: 'm1' } as any,
    [{ type: 'pushPermission' }],
    '',
    { page: () => undefined },
  );
  await settle();
  assert.deepEqual(last(), ['granted', 'fcm_rn_token_for_device_0004']);
  stop();
  assert.equal(removed, 1);
});
