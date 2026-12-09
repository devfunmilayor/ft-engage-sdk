import test from 'node:test';
import assert from 'node:assert/strict';
import { FtEngage, MemoryStorage } from '@ft-engage/sdk';
import type { ChatSnapshot } from '@ft-engage/sdk';
import { chatController } from '../src/chat_controller.ts';

test('chat v2 in React Native: starts with the chat key, sends, follows the app to the background, and tidies up', async () => {
  const paths: string[] = [];
  const conv = { id: 'c1', state: 'agent', agentName: 'Ada', lastSeq: 0, customerReadSeq: 0, agentReadSeq: 0, customerDeliveredSeq: 0 };
  const engage = await FtEngage.init({
    publicKey: 'pk_test_rn',
    endpoint: 'https://api.example.com',
    platform: 'ios',
    storage: new MemoryStorage(),
    flushIntervalMs: null,
    timezone: 'Africa/Lagos',
    fetch: async (url, init) => {
      const path = new URL(url).pathname;
      paths.push(`${init.method ?? 'GET'} ${path} ${(init.headers as Record<string, string>)?.authorization ?? ''}`);
      const body = init.body ? JSON.parse(String(init.body)) : {};
      const reply =
        path === '/v1/chat/session'
          ? { token: 'cs1.t', expiresAt: new Date(Date.now() + 3600_000).toISOString(), state: 'trial', theme: { teamName: 'Acme' }, options: {}, conversations: [] }
          : path === '/v1/chat/messages' && init.method === 'POST'
            ? { conversation: { ...conv, lastSeq: 1 }, messages: [{ id: 'm1', seq: 1, kind: 'text', author: 'customer', body: body.body, clientId: body.clientId, at: new Date().toISOString() }] }
            : { ok: true };
      return { status: 200, text: async () => JSON.stringify(reply) };
    },
  });
  let listener: ((s: string) => void) | null = null;
  let removed = false;
  const appState = { addEventListener: (_: 'change', fn: (s: string) => void) => ((listener = fn), { remove: () => (removed = true) }) };
  let last: ChatSnapshot | null = null;
  const c = chatController(engage, 'ck_test_rn', undefined, appState, (s) => (last = s));
  const chat = (await c.ready)!;
  await new Promise((r) => setTimeout(r, 10));
  assert.equal(last!.status, 'ready');
  assert.equal(last!.theme.teamName, 'Acme');
  assert.ok(paths.some((p) => p === 'POST /v1/chat/session Bearer ck_test_rn'), 'the session opens with the chat key, never the public key');

  chat.send('Hello from React Native');
  await new Promise((r) => setTimeout(r, 10));
  assert.deepEqual(last!.messages.map((m) => m.body), ['Hello from React Native']);
  assert.equal(last!.conversation?.id, 'c1');
  assert.ok(paths.some((p) => p === 'POST /v1/chat/messages Bearer cs1.t'), 'messages go with the session token');

  listener!('background');
  listener!('active');
  c.close();
  assert.equal(removed, true);
});

test('React Native screen sharing: once the customer agrees, masked frames from the native module are sent, only when the screen changes', async () => {
  const frames: string[] = [];
  const conv = { id: 'c1', state: 'agent', lastSeq: 1, customerReadSeq: 0, agentReadSeq: 0, customerDeliveredSeq: 0 };
  const engage = await FtEngage.init({
    publicKey: 'pk_test_rn',
    endpoint: 'https://api.example.com',
    platform: 'android',
    storage: new MemoryStorage(),
    flushIntervalMs: null,
    timezone: 'Africa/Lagos',
    fetch: async (url, init) => {
      const path = new URL(url).pathname;
      const body = init.body ? JSON.parse(String(init.body)) : {};
      if (path === '/v1/chat/screen/frame') frames.push(body.frame);
      const reply =
        path === '/v1/chat/session'
          ? { token: 'cs1.t', expiresAt: new Date(Date.now() + 3600_000).toISOString(), state: 'trial', theme: {}, options: {}, conversations: [conv] }
          : path === '/v1/chat/messages'
            ? { conversation: conv, messages: [] }
            : { ok: true };
      return { status: 200, text: async () => JSON.stringify(reply) };
    },
  });
  let shots = 0;
  const capture = () => async () => ({ data: 'AAAA', mime: 'image/webp' as const, width: 360, height: 780, hash: shots++ < 2 ? 'same' : 'changed', kind: 'image' as const });
  const c = chatController(engage, 'ck_test_rn', undefined, null, () => {}, capture);
  const chat = (await c.ready)!;
  await new Promise((r) => setTimeout(r, 10));
  chat.debugLiveEvent({ type: 'screen', action: 'ask', data: 'Ada' });
  await chat.answerScreenShare(true);
  await new Promise((r) => setTimeout(r, 1200));
  assert.ok(frames.length >= 2, `frames were sent (${frames.length})`);
  assert.ok(frames.length < shots, 'an unchanged screen is not sent again');
  assert.equal(frames[0], 'data:image/webp;base64,AAAA');
  await chat.stopScreenShare();
  const after = frames.length;
  await new Promise((r) => setTimeout(r, 700));
  assert.equal(frames.length, after, 'nothing is sent after stopping');
  c.close();
});
