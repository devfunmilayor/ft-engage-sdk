import test from 'node:test';
import assert from 'node:assert/strict';
import type { Fetch } from '../src/chat/types.ts';
import { FtEngageChat } from '../src/chat/engine.ts';
import { MessengerData, visibleTabs } from '../src/messenger/data.ts';
import { NO_FEATURES } from '../src/messenger/types.ts';

const server = (fail: string[] = []) => {
  const calls: Array<{ path: string; method: string; body: Record<string, unknown> | undefined }> = [];
  const fetch = async (url: string | URL, init?: { method?: string; body?: unknown }) => {
    const path = new URL(String(url)).pathname;
    calls.push({ path, method: init?.method ?? 'GET', body: init?.body ? JSON.parse(String(init.body)) : undefined });
    const answer: unknown = path === '/v1/chat/session' ? { token: 't', expiresAt: new Date(Date.now() + 3_600_000).toISOString(), state: 'active', conversations: [] }
      : path === '/v1/chat/help' ? { topics: [], mostRead: [{ id: 'a1', title: 'Refunds', topic: 'Money', summary: 'Days' }], articles: [] }
      : path === '/v1/chat/help/a1' ? { id: 'a1', title: 'Refunds', topic: 'Money', summary: 'Days', steps: [], body: ['Five days.'] }
      : {};
    const bad = fail.find((f) => path.endsWith(f));
    return new Response(JSON.stringify(bad ? { error: 'no_email' } : answer), { status: bad ? 409 : 200 });
  };
  return { calls, fetch: fetch as unknown as Fetch };
};

const start = async (fail?: string[]) => {
  const s = server(fail);
  const chat = await FtEngageChat.start({ chatKey: 'ck_test', endpoint: 'https://api.example.com', fetch: s.fetch });
  return { ...s, chat, data: new MessengerData(chat) };
};

test('published articles are served when the app has no source, body and all', async () => {
  const x = await start();
  const [first] = await x.data.servedHelp.search('');
  assert.equal(first!.title, 'Refunds');
  assert.deepEqual((await x.data.servedHelp.article!('a1')).body, ['Five days.']);
  assert.deepEqual(visibleTabs({ ...NO_FEATURES, help: true, tabs: { order: ['help'], first: null } }, true), ['help']);
  x.data.dispose();
});

test('mute is put back when refused and a refused copy says why', async () => {
  const x = await start(['/mute', '/email']);
  assert.equal(await x.data.setMuted('c1', true), false);
  assert.deepEqual(x.data.snapshot.features.mutedChats, []);
  assert.equal(await x.data.emailChat('c1'), 'There is no email address on your account.');
  x.data.dispose();
});

test('a topic travels with the message that opens the chat', async () => {
  const x = await start();
  x.chat.openNewConversation();
  x.chat.send('Cards', { topicId: 't1' });
  await new Promise((r) => setTimeout(r, 50));
  assert.equal(x.calls.find((c) => c.path === '/v1/chat/messages' && c.method === 'POST')?.body?.topicId, 't1');
  x.data.dispose();
});
