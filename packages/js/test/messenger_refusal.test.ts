import test from 'node:test';
import assert from 'node:assert/strict';
import type { Fetch } from '../src/chat/types.ts';
import { FtEngageChat } from '../src/chat/engine.ts';
import { MessengerData } from '../src/messenger/data.ts';
import { MemoryStorage } from '../src/storage.ts';

const tick = () => new Promise((r) => setTimeout(r, 30));

const server = () => {
  const state = { refused: false, down: false };
  const fetch = async (url: string | URL) => {
    if (state.down) throw new TypeError('offline');
    const path = new URL(String(url)).pathname;
    const no = state.refused && path === '/v1/chat/history';
    const conversation = { id: 'c1', state: 'open', createdAt: new Date().toISOString(), lastSeq: 0, rating: null, agentName: null };
    const answer: unknown = no ? { error: 'identity_required' }
      : path === '/v1/chat/session' ? { token: 't', expiresAt: new Date(Date.now() + 3_600_000).toISOString(), state: 'active', conversations: [conversation] }
      : path === '/v1/chat/messages' ? { conversation, messages: [], more: false }
      : path === '/v1/chat/state' ? { state: 'active', features: { chats: true, history: true, tabs: { order: ['chats'], first: null } } }
      : path === '/v1/chat/history' ? { chats: [], nextCursor: null }
      : {};
    return new Response(JSON.stringify(answer), { status: no ? 403 : 200 });
  };
  return { state, fetch: fetch as unknown as Fetch };
};

const start = (s: ReturnType<typeof server>, storage: MemoryStorage, user?: string) =>
  FtEngageChat.start({ chatKey: 'ck_test', endpoint: 'https://api.example.com', fetch: s.fetch, storage, installId: 'inst_1', ...(user ? { user: { id: user, hash: 'h' } } : {}) });

test('a refused chat list is not undone by the next state answer, and can be tried again', async () => {
  const s = server();
  s.state.refused = true;
  const chat = await start(s, new MemoryStorage(), 'ada');
  const data = new MessengerData(chat, { jitter: () => 0 });
  await data.start();
  await data.loadHistory();
  await data.loadState();
  assert.equal(data.snapshot.status, 'signin');

  s.state.refused = false;
  await data.reload();
  assert.equal(data.snapshot.status, 'ready');
  data.dispose();
  chat.dispose();
});

for (const next of ['bayo', undefined]) {
  test(`chats kept on the device are not shown to ${next ?? 'a signed out visitor'}`, async () => {
    const s = server();
    const storage = new MemoryStorage();
    const first = await start(s, storage, 'ada');
    await tick();
    s.state.down = true;
    first.send('only mine');
    await tick();
    first.dispose();
    const chat = await start(s, storage, next);
    assert.equal(chat.snapshot.conversation, null);
    assert.deepEqual(chat.snapshot.messages, []);
    chat.dispose();
  });
}

test('a visitor who signs in keeps what is on the device', async () => {
  const s = server();
  const storage = new MemoryStorage();
  s.state.down = true;
  const first = await start(s, storage);
  first.send('before signing in');
  await tick();
  first.dispose();
  const chat = await start(s, storage, 'ada');
  assert.deepEqual(chat.snapshot.messages.map((m) => m.body), ['before signing in']);
  chat.dispose();
});
