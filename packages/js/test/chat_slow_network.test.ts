import test from 'node:test';
import assert from 'node:assert/strict';
import type { Fetch } from '../src/chat/types.ts';
import { FtEngageChat } from '../src/chat/engine.ts';
import { MessengerData } from '../src/messenger/data.ts';

const tick = () => new Promise((r) => setTimeout(r, 20));
const conversation = (id: string) => ({ id, state: 'agent', createdAt: '2027-01-01T10:00:00.000Z', lastSeq: 1, customerReadSeq: 1, rating: null, agentName: null });

/** Two open chats, answers that can be held back, and a record of where each message went. */
const server = () => {
  const sentTo: Array<string | undefined> = [];
  const held = new Map<string, Promise<void>>();
  const state = { down: false };
  const hold = (key: string) => {
    let release = () => {};
    held.set(key, new Promise<void>((r) => (release = r)));
    return () => release();
  };
  const fetch = async (url: string | URL, init?: { method?: string; body?: unknown }) => {
    if (state.down) throw new TypeError('offline');
    const u = new URL(String(url));
    const method = init?.method ?? 'GET';
    const asked = u.searchParams.get('conversationId') ?? '';
    const q = u.searchParams.get('q') ?? '';
    const key = `${method} ${u.pathname} ${asked}${q}`.trim();
    const wait = held.get(key);
    held.delete(key);
    await wait;
    let out: unknown = {};
    if (u.pathname === '/v1/chat/session') out = { token: 't', expiresAt: '2099-01-01T00:00:00.000Z', state: 'active', conversations: [conversation('a'), conversation('b')] };
    else if (u.pathname === '/v1/chat/history') out = { chats: [{ id: `found_${q}`, state: 'agent' }] };
    else if (u.pathname === '/v1/chat/messages' && method === 'GET') {
      const id = asked || 'a';
      out = { conversation: conversation(id), messages: [{ id: `m_${id}`, seq: 1, kind: 'text', author: 'agent', body: `hello from ${id}`, at: '2027-01-01T10:00:00.000Z' }], more: false };
    } else if (u.pathname === '/v1/chat/messages') {
      const body = JSON.parse(String(init!.body)) as { conversationId?: string };
      sentTo.push(body.conversationId);
      out = { conversation: conversation(body.conversationId ?? 'n'), messages: [] };
    }
    return new Response(JSON.stringify(out), { status: 200 });
  };
  return { sentTo, hold, state, fetch: fetch as unknown as Fetch };
};

const onA = async () => {
  const s = server();
  const chat = await FtEngageChat.start({ chatKey: 'ck_test', endpoint: 'https://api.example.com', fetch: s.fetch });
  await tick();
  await chat.view('a');
  await tick();
  return { s, chat };
};

const bodies = (chat: FtEngageChat) => chat.snapshot.messages.map((m) => m.body);

test('a message goes to the chat it was written in', async () => {
  const { s, chat } = await onA();
  s.state.down = true;
  chat.send('for a');
  await tick();
  s.state.down = false;
  await chat.view('b');
  await chat.refresh();
  await tick();
  assert.deepEqual(s.sentTo, ['a']);
  assert.equal(chat.snapshot.conversation?.id, 'b');
  assert.deepEqual(bodies(chat), ['hello from b']);
  chat.dispose();
});

test('a late reply does not bring back the chat that was left', async () => {
  const { s, chat } = await onA();
  const release = s.hold('GET /v1/chat/messages a');
  const refreshing = chat.refresh();
  await tick();
  await chat.view('b');
  release();
  await refreshing;
  assert.equal(chat.snapshot.conversation?.id, 'b');
  assert.deepEqual(bodies(chat), ['hello from b']);
  chat.dispose();
});

test('while an older chat is loading, no other chat is shown', async () => {
  const { s, chat } = await onA();
  const release = s.hold('GET /v1/chat/messages old');
  const viewing = chat.view('old');
  await chat.refresh();
  assert.equal(chat.snapshot.conversation, null);
  release();
  await viewing;
  assert.equal((chat.snapshot.conversation as { id: string } | null)?.id, 'old');
  chat.dispose();
});

test('a slow search does not replace the one typed after it', async () => {
  const { s, chat } = await onA();
  const data = new MessengerData(chat);
  const release = s.hold('GET /v1/chat/history re');
  const first = data.loadHistory('re');
  await tick();
  await data.loadHistory('refund');
  release();
  await first;
  assert.equal(data.snapshot.query, 'refund');
  assert.equal(data.snapshot.history![0]!.id, 'found_refund');
  data.dispose();
  chat.dispose();
});
