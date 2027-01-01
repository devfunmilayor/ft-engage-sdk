import { render } from './support/render.ts';
import type { Node } from './support/render.ts';
import { device } from './support/react_native_stub.ts';
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { FtEngageChat } from '@ft-engage/sdk';

// Loaded after the stubs above are in place.
const { EngageMessenger } = await import('../src/messenger/messenger.ts');
const { tourSteps } = await import('../src/messenger/tour.ts');

const fixture = (name: string) => JSON.parse(String(readFileSync(new URL(`../../contracts/fixtures/valid/${name}.json`, import.meta.url) as never)));
const tick = (ms = 30) => new Promise((r) => setTimeout(r, ms));

const server = () => {
  const session = { ...fixture('chatsession-messenger'), expiresAt: new Date(Date.now() + 3600_000).toISOString() };
  const state = fixture('chatstate-quiet');
  state.features.walkthrough.done = true;
  const replies: Record<string, any> = {
    'POST /v1/chat/session': session,
    'GET /v1/chat/state': state,
    'GET /v1/chat/history': fixture('chathistory-page'),
    'GET /v1/chat/calls': fixture('chatcalls-page'),
    'GET /v1/chat/inbox': fixture('chatinbox-page'),
    'GET /v1/chat/messages': { conversation: session.conversations[0], messages: [], more: false },
  };
  const requests: string[] = [];
  const bodies: Record<string, any> = {};
  const fetch = async (url: string, init: any = {}) => {
    const key = `${init.method ?? 'GET'} ${new URL(url).pathname}`;
    requests.push(key);
    if (init.body) bodies[key] = JSON.parse(init.body);
    return { status: 200, json: async () => replies[key] ?? {} };
  };
  return { state, requests, bodies, fetch: fetch as any };
};

const press = (all: (m: (n: Node) => boolean) => Node[], label: string) => {
  const found = all((n) => String(n.props.accessibilityLabel ?? '').startsWith(label) && !!n.props.onPress)[0];
  assert.ok(found, `"${label}" is on screen`);
  found.props.onPress();
};

test('the messenger lists chats and calls, opens a thread and asks consent before a call', async () => {
  const s = server();
  const chat = await FtEngageChat.start({ chatKey: 'ck_test_key', endpoint: 'https://api.test', fetch: s.fetch });
  const view = render(EngageMessenger, { chat, makeCall: () => assert.fail('no call before consent') });
  const settle = async () => {
    await view.settle();
    await tick();
    await view.settle();
  };
  await settle();
  await settle();
  assert.ok(view.text().includes('Chats'));
  assert.ok(view.text().join(' ').includes('Transfer not received'));
  press(view.all, 'Calls');
  await settle();
  assert.ok(view.text().join(' ').includes('Received, 4 min 12 s'));
  assert.ok(s.requests.includes('POST /v1/chat/calls/seen'));
  press(view.all, 'Updates');
  await settle();
  press(view.all, 'Mark all read');
  await settle();
  assert.ok(s.requests.includes('POST /v1/chat/inbox/read'));
  view.unmount();
  chat.dispose();
});

test('the walkthrough drops the parts a company switched off', () => {
  const features = { ...server().state.features, calls: false, inbox: false, history: false };
  const names = tourSteps({ features, theme: null } as any, false, false, false).map((x) => x.name);
  assert.ok(names.includes('welcome') && names.includes('done'));
  assert.ok(!names.includes('calls') && !names.includes('history') && !names.includes('updates') && !names.includes('help'));
});

test('the team can draw on a shared screen and the drawing goes when sharing stops', async () => {
  const s = server();
  const chat = await FtEngageChat.start({ chatKey: 'ck_test_key', endpoint: 'https://api.test', fetch: s.fetch });
  const screen = (action: string, data = '') => chat.debugLiveEvent({ type: 'screen', action, data, conversationId: chat.snapshot.conversation!.id });
  await chat.refresh();
  await chat.shareScreen(['point', 'highlight']);
  assert.deepEqual(s.bodies['POST /v1/chat/screen'].tools, ['point', 'highlight']);
  screen('highlight', '0.1,0.2,0.3,0.4');
  assert.deepEqual(chat.snapshot.highlight, { x: 0.1, y: 0.2, w: 0.3, h: 0.4 });
  screen('clear');
  assert.equal(chat.snapshot.highlight, null);
  screen('stopped');
  assert.equal(chat.snapshot.screen, null);
  chat.dispose();
});

test('a chat can be searched from its menu', async () => {
  const s = server();
  const chat = await FtEngageChat.start({ chatKey: 'ck_test_key', endpoint: 'https://api.test', fetch: s.fetch });
  const view = render(EngageMessenger, { chat });
  const settle = async () => {
    await view.settle();
    await tick();
    await view.settle();
  };
  await settle();
  await settle();
  press(view.all, 'Transfer not received');
  await settle();
  press(view.all, 'More');
  await settle();
  press(view.all, 'Search in this chat');
  await settle();
  const box = view.all((n) => n.props.accessibilityLabel === 'Search in this chat' && !!n.props.onChangeText)[0]!;
  box.props.onChangeText('nothing like this');
  await settle();
  assert.ok(view.text().join(' ').includes('No message has that word.'));
  press(view.all, 'Close search');
  await settle();
  assert.ok(!view.text().join(' ').includes('No message has that word.'));
  view.unmount();
  chat.dispose();
});

test('a tablet shows the list and the open chat side by side', async () => {
  device.width = 900;
  const s = server();
  const chat = await FtEngageChat.start({ chatKey: 'ck_test_key', endpoint: 'https://api.test', fetch: s.fetch });
  const view = render(EngageMessenger, { chat });
  const settle = async () => {
    await view.settle();
    await tick();
    await view.settle();
  };
  await settle();
  await settle();
  assert.ok(view.text().includes('Nothing selected'));
  press(view.all, 'Transfer not received');
  await settle();
  assert.ok(!view.text().includes('Nothing selected'));
  assert.ok(view.all((n) => n.props.accessibilityLabel === 'More').length > 0);
  assert.ok(view.all((n) => n.props.accessibilityRole === 'tab').length > 0);
  device.width = 360;
  view.unmount();
  chat.dispose();
});
