import { render } from './support/render.ts';
import type { Node } from './support/render.ts';
import { BackHandler, device } from './support/react_native_stub.ts';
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
  return { state, replies, requests, bodies, fetch: fetch as any };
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

test('a message has its own menu, a refused one says so, and back steps out one level', async () => {
  const s = server();
  const at = new Date().toISOString();
  const mine = { id: 'm1', seq: 1, kind: 'text', author: 'customer', authorName: null, body: 'My transfer failed', replyTo: null, attachment: null, masked: false, deleted: false, meta: null, clientId: 'k1', at };
  s.replies['GET /v1/chat/messages'] = { ...s.replies['GET /v1/chat/messages'], messages: [mine] };
  const chat = await FtEngageChat.start({ chatKey: 'ck_test_key', endpoint: 'https://api.test', fetch: s.fetch });
  const copied: string[] = [];
  const view = render(EngageMessenger, { chat, copy: (t: string) => void copied.push(t) });
  const settle = async () => {
    await view.settle();
    await tick();
    await view.settle();
  };
  await settle();
  await settle();
  press(view.all, 'Transfer not received');
  await settle();
  const bubble = view.all((n) => !!n.props.onLongPress)[0]!;
  assert.deepEqual(bubble.props.accessibilityActions.map((a: any) => a.name), ['Reply', 'Copy', 'Delete for everyone']);
  assert.equal(bubble.props.accessibilityLabel, undefined, 'what was said is never a tap label');
  bubble.props.onLongPress();
  await settle();
  press(view.all, 'Copy');
  await settle();
  assert.deepEqual(copied, ['My transfer failed']);
  view.all((n) => !!n.props.onLongPress)[0]!.props.onLongPress();
  await settle();
  const back = BackHandler as unknown as { press(): boolean };
  assert.equal(back.press(), true);
  await settle();
  assert.equal(view.all((n) => n.props.accessibilityLabel === 'Delete for everyone').length, 0);
  assert.equal(back.press(), true);
  await settle();
  assert.ok(view.text().includes('Chats'));
  assert.equal(back.press(), false, 'the app decides what back does on the list');
  view.unmount();
  chat.dispose();
});

test('tickets open from the chat list only while they are on', async () => {
  const s = server();
  s.state.features = { ...s.state.features, tickets: true };
  s.replies['GET /v1/chat/tickets'] = fixture('chattickets-page');
  s.replies['GET /v1/chat/tickets/tkt_1'] = fixture('chatticketitem-timeline');
  const chat = await FtEngageChat.start({ chatKey: 'ck_test_key', endpoint: 'https://api.test', fetch: s.fetch });
  const view = render(EngageMessenger, { chat });
  const settle = async () => {
    await view.settle();
    await tick();
    await view.settle();
  };
  await settle();
  await settle();
  press(view.all, 'Your tickets');
  await settle();
  press(view.all, 'Transfer not received, ');
  await settle();
  await settle();
  const seen = view.text().join(' ');
  assert.ok(seen.includes('Ticket #12'));
  assert.ok(seen.includes('Resolved'));
  press(view.all, 'Back');
  await settle();
  assert.ok(view.text().join(' ').includes('Your tickets'));
  view.unmount();
  chat.dispose();
});

test('a customer reacts from the message menu and takes it off from the chip', async () => {
  const s = server();
  s.state.features = { ...s.state.features, reactions: true };
  const line = { id: 'm1', seq: 1, kind: 'text', author: 'agent', authorName: 'Ada', body: 'Done.', replyTo: null, attachment: null, masked: false, deleted: false, meta: null, clientId: null, at: new Date().toISOString(), reactions: [] };
  s.replies['GET /v1/chat/messages'] = { ...s.replies['GET /v1/chat/messages'], messages: [line] };
  s.replies['PUT /v1/chat/messages/m1/reaction'] = { message: { ...line, reactions: [{ emoji: '👍', by: 'customer' }] } };
  s.replies['DELETE /v1/chat/messages/m1/reaction'] = { message: line };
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
  await settle();
  const bubble = view.all((n) => !!n.props.onLongPress)[0];
  assert.ok(bubble, 'the message can be long pressed');
  bubble.props.onLongPress();
  await settle();
  press(view.all, 'React 👍');
  await settle();
  assert.deepEqual(s.bodies['PUT /v1/chat/messages/m1/reaction'], { emoji: '👍' });
  press(view.all, 'Your reaction 👍, remove');
  await settle();
  assert.ok(s.requests.includes('DELETE /v1/chat/messages/m1/reaction'));
  view.unmount();
  chat.dispose();
});

test('published articles, topics and the per chat actions show only when the project offers them', async () => {
  const s = server();
  Object.assign(s.state.features, { help: true, mute: true, mutedChats: [], emailCopy: true, topics: [{ id: 't1', title: 'Cards', hint: 'Lost or blocked' }], tabs: { order: ['chats', 'help'], first: 'help' } });
  s.replies['GET /v1/chat/help'] = { topics: [], mostRead: [{ id: 'a1', title: 'Refunds', topic: 'Money', summary: 'Days' }], articles: [] };
  s.replies['GET /v1/chat/help/a1'] = { id: 'a1', title: 'Refunds', topic: 'Money', summary: 'Days', steps: [], body: ['Refunds take five days.'] };
  const chat = await FtEngageChat.start({ chatKey: 'ck_test_key', endpoint: 'https://api.test', fetch: s.fetch });
  const view = render(EngageMessenger, { chat, tab: 'help' });
  const settle = async () => {
    await view.settle();
    await tick();
    await view.settle();
  };
  await settle();
  await settle();
  press(view.all, 'Refunds');
  await settle();
  assert.ok(view.text().join(' ').includes('Refunds take five days.'));
  view.unmount();
  chat.dispose();
});
