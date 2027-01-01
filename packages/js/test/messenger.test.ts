import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { parseHTML } from 'linkedom';
import { FtEngageChat } from '../src/index.ts';
import { MessengerData } from '../src/messenger/data.ts';
import { mountMessenger } from '../src/messenger/widget.ts';
import { callCardAlert, callCardTitle } from '../src/messenger/format.ts';
import { markMatches, searchMessages } from '../src/chat/search.ts';

const fixture = (name: string) => JSON.parse(readFileSync(new URL(`../../contracts/fixtures/valid/${name}.json`, import.meta.url), 'utf8'));
const tick = (ms = 20) => new Promise((r) => setTimeout(r, ms));

const server = (change: (replies: Record<string, any>) => void = () => undefined) => {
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
    'POST /v1/chat/calls': fixture('chatcallaction-ringing'),
  };
  change(replies);
  const requests: string[] = [];
  const bodies: Record<string, any> = {};
  const fetch = async (url: string, init: any = {}) => {
    const key = `${init.method ?? 'GET'} ${new URL(url).pathname}`;
    requests.push(key);
    if (init.body) bodies[key] = JSON.parse(init.body);
    return { status: 200, json: async () => replies[key] ?? {} };
  };
  return { replies, requests, bodies, fetch: fetch as any };
};

const start = (s: ReturnType<typeof server>) => FtEngageChat.start({ chatKey: 'ck_test_key', endpoint: 'https://api.test', fetch: s.fetch });

const dom = () => {
  const { window, document } = parseHTML('<html><body></body></html>');
  Object.assign(globalThis, { window, document, Audio: class {} });
};

const click = (el: Element | null | undefined) => {
  assert.ok(el, 'the control is on screen');
  el.dispatchEvent(new (globalThis as any).window.Event('click'));
};

test('the messenger says what it is, reads the switches and keeps unknown values unknown', async () => {
  const s = server();
  const chat = await start(s);
  const data = new MessengerData(chat, { jitter: () => 0, presenceMs: 40 });
  await data.start();
  assert.deepEqual(s.bodies['POST /v1/chat/session'].client, { messenger: 1 });
  assert.equal(data.snapshot.status, 'ready');
  assert.equal(data.snapshot.teamOnline, true);
  await data.loadHistory();
  await tick(80);
  assert.equal(data.snapshot.teamOnline, null);
  assert.ok(data.snapshot.history!.every((h) => h.agentOnline === null));
  data.dispose();
  chat.dispose();
});

test('a paused session sends nothing to chat routes until a settings event reopens it', async () => {
  const s = server((r) => {
    r['POST /v1/chat/session'] = { ...r['POST /v1/chat/session'], state: 'paused', conversations: [] };
    r['GET /v1/chat/state'] = { ...r['GET /v1/chat/state'], state: 'paused' };
  });
  const chat = await start(s);
  const data = new MessengerData(chat, { jitter: () => 0 });
  await data.start();
  chat.send('held back');
  chat.show();
  await tick();
  const chatRoutes = () => s.requests.filter((r) => /messages|history|read/.test(r));
  assert.deepEqual(chatRoutes(), []);
  assert.equal(data.snapshot.status, 'paused');
  s.replies['POST /v1/chat/session'] = { ...s.replies['POST /v1/chat/session'], state: 'active' };
  s.replies['GET /v1/chat/state'] = { ...s.replies['GET /v1/chat/state'], state: 'active' };
  data.overview(['settings']);
  await tick(60);
  assert.equal(data.snapshot.status, 'ready');
  assert.ok(chatRoutes().length > 0);
  data.dispose();
  chat.dispose();
});

test('the widget shows chats, calls and updates, and hides what is switched off', async () => {
  dom();
  const s = server();
  const chat = await start(s);
  const m = mountMessenger(chat, { open: true, jitter: () => 0 });
  await m.ready;
  await tick();
  const q = (sel: string) => m.root.querySelector(sel);
  const text = () => m.root.querySelector('.msgr')!.textContent!;
  assert.match(text(), /Transfer not received/);
  click(q('[data-tour="tab-calls"]'));
  await tick();
  assert.match(text(), /Received, 4 min 12 s/);
  assert.ok(s.requests.includes('POST /v1/chat/calls/seen'));
  click(q('[data-tour="tab-updates"]'));
  await tick();
  click(q('.read-all'));
  await tick();
  assert.ok(s.requests.includes('POST /v1/chat/inbox/read'));
  s.replies['GET /v1/chat/state'].features = { ...s.replies['GET /v1/chat/state'].features, calls: false, inbox: false };
  m.data.overview(['settings']);
  await tick(60);
  assert.equal(q('[data-tour="tab-calls"]'), null);
  assert.equal(q('[data-tour="tab-updates"]'), null);
  m.destroy();
  chat.dispose();
});

test('a call asks for consent first, then is placed and can be ended', async () => {
  dom();
  const s = server();
  const chat = await start(s);
  const started: boolean[] = [];
  const m = mountMessenger(chat, { open: true, jitter: () => 0, makeCall: () => ({ start: async (offerer: boolean) => void started.push(offerer), mute: () => undefined, hangUp: async () => undefined }) });
  (m.data as any).link = { subscribe: () => () => undefined };
  await m.ready;
  await tick();
  const q = (sel: string) => m.root.querySelector(sel);
  click(q('[data-tour="tab-calls"]'));
  await tick();
  click(q('.call-us'));
  await tick();
  assert.match(q('.sheet')!.textContent!, /This call is recorded/);
  assert.ok(!s.requests.includes('POST /v1/chat/calls'));
  click(q('.sheet .yes'));
  await tick();
  assert.ok(s.requests.includes('POST /v1/chat/calls'));
  assert.deepEqual(started, [false]);
  click(q('.callscreen .hang'));
  await tick();
  assert.equal(q('.callscreen'), null);
  assert.ok(s.requests.some((r) => r.endsWith('/end')));
  m.destroy();
  chat.dispose();
});

test('the walkthrough shows once and skipping it is saved', async () => {
  dom();
  const s = server((r) => (r['GET /v1/chat/state'].features.walkthrough.done = false));
  const chat = await start(s);
  const m = mountMessenger(chat, { open: true, jitter: () => 0 });
  await m.ready;
  await tick(40);
  const q = (sel: string) => m.root.querySelector(sel);
  assert.match(q('.coach')!.textContent!, /Welcome to Marula support/);
  click(q('.coach .next'));
  assert.match(q('.coach')!.textContent!, /Every chat is kept/);
  click(q('.coach .skip'));
  await tick();
  assert.equal(q('.coach'), null);
  assert.deepEqual(s.bodies['PUT /v1/chat/tour'], { version: 1, status: 'skipped', step: 1 });
  m.destroy();
  chat.dispose();
});

test('a call is a card in the chat that says how it went and offers a call back', async () => {
  const s = server((r) => {
    r['GET /v1/chat/messages'] = { ...r['GET /v1/chat/messages'], messages: [fixture('chatmessage-calldeclined')] };
  });
  dom();
  const chat = await start(s);
  const ui = mountMessenger(chat, { open: true, makeCall: () => ({}) as any, jitter: () => 0 });
  await ui.ready;
  await tick();
  click(ui.root.querySelector('.rows .item'));
  await tick(60);
  const card = ui.root.querySelector('.callcard');
  assert.ok(card, 'the call shows as a card');
  assert.equal(card.querySelector('b')!.textContent, 'Call declined');
  ui.destroy();
  chat.dispose();
});

test('a call card reads from the customer\'s side', () => {
  const meta = (callStatus: string, by: string, callReason?: string) => ({ event: 'call' as const, callStatus, by: by as 'agent', callReason });
  assert.equal(callCardTitle(meta('ended', 'agent', 'completed')), 'Voice call');
  assert.equal(callCardTitle(meta('missed', 'agent', 'no_answer')), 'Missed call');
  assert.equal(callCardTitle(meta('missed', 'agent', 'cancelled')), 'Missed call');
  assert.equal(callCardTitle(meta('missed', 'customer', 'no_answer')), 'Call not answered');
  assert.equal(callCardTitle(meta('missed', 'customer', 'cancelled')), 'Call cancelled');
  assert.equal(callCardTitle(meta('missed', 'customer', 'declined')), 'Call declined');
  assert.equal(callCardAlert(meta('missed', 'agent', 'no_answer')), true);
  assert.equal(callCardAlert(meta('missed', 'agent', 'declined')), false);
  assert.equal(callCardAlert(meta('missed', 'customer', 'no_answer')), false);
});

test('a pinned chat goes to the top and stays pinned on this device', async () => {
  const s = server();
  dom();
  const chat = await start(s);
  const data = new MessengerData(chat, { jitter: () => 0 });
  await data.start();
  await data.togglePin('c-old');
  assert.deepEqual(data.snapshot.pins, ['c-old']);
  const again = new MessengerData(chat, { jitter: () => 0 });
  await again.start();
  assert.deepEqual(again.snapshot.pins, ['c-old']);
  await again.togglePin('c-old');
  assert.deepEqual(again.snapshot.pins, []);
  data.dispose();
  again.dispose();
  chat.dispose();
});

test('the chat list puts pinned chats under their own heading', async () => {
  const s = server();
  dom();
  const chat = await start(s);
  const ui = mountMessenger(chat, { open: true, jitter: () => 0 });
  await ui.ready;
  await tick(60);
  const rows = ui.root.querySelectorAll('.rows .item');
  assert.ok(rows.length >= 1);
  assert.equal(ui.root.querySelector('.rows .group'), null);
  const last = s.replies['GET /v1/chat/history'].chats.at(-1);
  await ui.data.togglePin(last.id);
  assert.equal(ui.root.querySelector('.rows .group')!.textContent, 'Pinned');
  assert.ok(ui.root.querySelector('.rows .item')!.textContent!.includes(last.title ?? last.agentName));
  ui.destroy();
  chat.dispose();
});

test('search in a chat keeps the matching messages and marks the words', async () => {
  const msg = (body: string, extra: object = {}) => ({ id: body, seq: 1, author: 'agent', kind: 'text', body, deleted: false, at: '2026-12-30T10:00:00.000Z', ...extra }) as never;
  const all = [msg('Your Transfer is on its way'), msg('transfer failed', { deleted: true }), msg('transfer', { kind: 'system' }), msg('Thanks')];
  assert.deepEqual(searchMessages(all, ' transfer ').map((m) => m.id), ['Your Transfer is on its way']);
  assert.equal(searchMessages(all, '').length, 4);
  assert.deepEqual(markMatches('a (b) A', '(b)'), [{ text: 'a ', match: false }, { text: '(b)', match: true }, { text: ' A', match: false }]);
});

test('the thread has a search box that filters the chat', async () => {
  const s = server();
  dom();
  const chat = await start(s);
  const ui = mountMessenger(chat, { open: true, jitter: () => 0 });
  await ui.ready;
  await tick(60);
  click(ui.root.querySelector('.rows .item'));
  await tick(60);
  click(ui.root.querySelector('[aria-label="More"]'));
  click(Array.from(ui.root.querySelectorAll('.menu button') as unknown as ArrayLike<Element>).find((b) => b.textContent === 'Search in this chat'));
  const find = ui.root.querySelector('.find') as unknown as HTMLInputElement;
  assert.equal(ui.root.querySelector('.finder')!.hasAttribute('hidden'), false);
  find.value = 'nothing like this';
  find.dispatchEvent(new (find.ownerDocument.defaultView as any).Event('input'));
  assert.equal(ui.root.querySelector('.list .empty')!.textContent, 'No message has that word.');
  assert.equal(ui.root.querySelectorAll('.bubble').length, 0);
  ui.destroy();
  chat.dispose();
});

test('on a wide screen the panel can hold the list and the open chat together', async () => {
  const s = server();
  dom();
  (globalThis as any).innerWidth = 1200;
  const chat = await start(s);
  const ui = mountMessenger(chat, { open: true, wide: true, jitter: () => 0 });
  await ui.ready;
  await tick(60);
  assert.ok(ui.root.querySelector('.panel.wide'));
  assert.ok(ui.root.querySelector('.pane:not(.side)')!.textContent!.includes('Nothing selected'));
  click(ui.root.querySelector('.side .rows .item'));
  await tick(60);
  assert.ok(ui.root.querySelector('.side .rows .item'));
  assert.ok(ui.root.querySelector('.pane.thread'));
  assert.equal(ui.root.querySelector('.tabs')!.hasAttribute('hidden'), false);
  click(ui.root.querySelector('.side [aria-label="Shrink support"]') ?? ui.root.querySelector('[aria-label="Shrink support"]'));
  assert.equal(ui.root.querySelector('.panel.wide'), null);
  delete (globalThis as any).innerWidth;
  ui.destroy();
  chat.dispose();
});

const line = (seq: number, over: Record<string, unknown> = {}) => ({ id: `m${seq}`, seq, kind: 'text', author: 'agent', authorName: 'Ada', body: 'Done.', replyTo: null, attachment: null, masked: false, deleted: false, meta: null, clientId: null, at: '2027-01-01T09:00:00.000Z', reactions: [], ...over });

const withTickets = (r: Record<string, any>) => {
  r['GET /v1/chat/state'].features = { ...r['GET /v1/chat/state'].features, tickets: true, reactions: true };
  r['GET /v1/chat/tickets'] = fixture('chattickets-page');
  r['GET /v1/chat/tickets/tkt_1'] = fixture('chatticketitem-timeline');
};

test('tickets are unknown until asked for, and a tickets note reads them again', async () => {
  const s = server(withTickets);
  const chat = await start(s);
  const data = new MessengerData(chat, { jitter: () => 0 });
  await data.start();
  assert.equal(data.snapshot.tickets, null);
  data.overview(['tickets']);
  await tick(40);
  assert.equal(s.requests.filter((r) => r === 'GET /v1/chat/tickets').length, 0, 'nothing is fetched before the list is opened');
  await data.loadTickets();
  assert.equal(data.snapshot.tickets![0]!.number, 12);
  assert.equal((await data.ticket('tkt_1'))!.timeline!.length, 2);
  data.overview(['tickets']);
  await tick(40);
  assert.equal(s.requests.filter((r) => r === 'GET /v1/chat/tickets').length, 2);
  data.dispose();
  chat.dispose();
});

test('a reaction shows at once, is sent, and a removed one is deleted', async () => {
  const s = server((r) => {
    withTickets(r);
    r['GET /v1/chat/messages'] = { ...r['GET /v1/chat/messages'], messages: [line(1)] };
    r['PUT /v1/chat/messages/m1/reaction'] = { message: line(1, { reactions: [{ emoji: '👍', by: 'customer' }] }) };
    r['DELETE /v1/chat/messages/m1/reaction'] = { message: line(1) };
  });
  const chat = await start(s);
  await chat.refresh();
  const done = chat.react('m1', '👍');
  assert.deepEqual(chat.snapshot.messages[0]!.reactions, [{ emoji: '👍', by: 'customer' }]);
  assert.equal(await done, true);
  assert.deepEqual(s.bodies['PUT /v1/chat/messages/m1/reaction'], { emoji: '👍' });
  await chat.react('m1', null);
  assert.deepEqual(chat.snapshot.messages[0]!.reactions, []);
  assert.equal(await chat.react('missing', '👍'), false);
  chat.dispose();
});

test('the widget offers tickets only while they are on, and opens one with its timeline', async () => {
  dom();
  const s = server(withTickets);
  const chat = await start(s);
  const m = mountMessenger(chat, { open: true, jitter: () => 0 });
  await m.ready;
  await tick();
  click(m.root.querySelector('.tentry'));
  await tick();
  assert.match(m.root.querySelector('.msgr')!.textContent!, /Transfer not received/);
  click(m.root.querySelector('.rows .item'));
  await tick();
  assert.match(m.root.querySelector('.msgr')!.textContent!, /Ticket #12/);
  assert.match(m.root.querySelector('.msgr')!.textContent!, /Resolved/);
  assert.match(m.root.querySelector('.msgr')!.textContent!, /Open the chat/);
  m.destroy();
  chat.dispose();
});

test('a message in the messenger takes a reaction from its picker and shows it', async () => {
  dom();
  const s = server((r) => {
    withTickets(r);
    r['GET /v1/chat/messages'] = { ...r['GET /v1/chat/messages'], messages: [line(1)] };
    r['PUT /v1/chat/messages/m1/reaction'] = { message: line(1, { reactions: [{ emoji: '👍', by: 'customer' }] }) };
  });
  const chat = await start(s);
  const m = mountMessenger(chat, { open: true, jitter: () => 0 });
  await m.ready;
  await tick();
  click(m.root.querySelector('.rows .item'));
  await tick(60);
  click(m.root.querySelector('button[aria-label="React 👍"]'));
  await tick(40);
  assert.deepEqual(s.bodies['PUT /v1/chat/messages/m1/reaction'], { emoji: '👍' });
  assert.ok(m.root.querySelector('.reaction.own'));
  m.destroy();
  chat.dispose();
});
