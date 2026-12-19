import test from 'node:test';
import assert from 'node:assert/strict';
import { FtEngage, MemoryStorage, watchSupportChat } from '../src/index.ts';

test('the customer chats with the AI agent, asks for a person, and the chat is read back', async () => {
  const calls: Array<{ method: string; path: string; body: any }> = [];
  let handoff = 200;
  const engage = await FtEngage.init({
    publicKey: 'pk_test_abc',
    endpoint: 'https://api.example.com',
    platform: 'web',
    storage: new MemoryStorage(),
    flushIntervalMs: null,
    fetch: async (url, init) => {
      const u = new URL(url);
      calls.push({ method: init.method, path: u.pathname, body: init.body ? JSON.parse(init.body) : null });
      if (u.pathname === '/v1/support/chat/handoff') return { status: handoff, text: async () => '{}' };
      if (u.pathname === '/v1/support/chat') {
        return {
          status: 200,
          text: async () =>
            JSON.stringify({
              conversation: { id: 'c1', status: 'bot' },
              messages: [
                { id: 'm1', author: 'customer', body: 'Hi', at: '2026-12-08T10:00:00Z' },
                { id: 'm2', author: 'bot', body: 'Hello!', at: '2026-12-08T10:00:01Z' },
                { id: 'x', author: 'hacker', body: 'no', at: 'now' },
              ],
            }),
        };
      }
      return { status: 200 };
    },
  });
  const chat = await engage.supportChat();
  assert.deepEqual(chat?.messages.map((m) => m.author), ['customer', 'bot']);
  const after = await engage.sendSupportMessage('  Hi ', { current: { id: 'c1', status: 'bot', messages: [{ id: 'm1', author: 'customer', body: 'Hi', at: '2026-12-08T10:00:00Z' }] } });
  assert.deepEqual(after?.messages.map((m) => m.id), ['m1', 'm2'], 'no duplicates');
  assert.equal(calls.find((c) => c.method === 'POST' && c.path === '/v1/support/chat')?.body.body, 'Hi');
  assert.equal(await engage.sendSupportMessage('   '), null);
  assert.equal(await engage.talkToPerson(), 'connecting');
  handoff = 402;
  assert.equal(await engage.talkToPerson(), 'team_unavailable');
});

test('the live chat connects with the public key and install id and reports each push', () => {
  const sent: any[] = [];
  const pushes: unknown[] = [];
  let closed = false;
  const socket = { onopen: null as null | (() => void), onmessage: null as null | ((e: { data: unknown }) => void), onclose: null, send: (d: string) => sent.push(JSON.parse(d)), close: () => (closed = true) };
  const stop = watchSupportChat('wss://live.test/v1/graphql/ws', 'pk_test_abc', 'inst_1', (c) => pushes.push(c), () => socket);
  socket.onopen!();
  assert.deepEqual(sent[0], { type: 'connection_init', payload: { authorization: 'Bearer pk_test_abc', installId: 'inst_1' } });
  socket.onmessage!({ data: JSON.stringify({ type: 'connection_ack' }) });
  assert.match(sent[1].payload.query, /myChat/);
  socket.onmessage!({ data: JSON.stringify({ id: '1', type: 'next', payload: { data: { myChat: { id: 'c1', status: 'assigned', messages: [{ id: 'm1', author: 'agent', body: 'Hi, Tolu here.', at: '2026-12-08T10:00:00Z' }] } } } }) });
  assert.deepEqual(pushes, [{ id: 'c1', status: 'assigned', messages: [{ id: 'm1', author: 'agent', body: 'Hi, Tolu here.', at: '2026-12-08T10:00:00Z' }], call: null }]);
  stop();
  assert.equal(closed, true);
});

test('a dropped live socket is opened again, so a ringing call still arrives', async () => {
  const sockets: any[] = [];
  const pushes: any[] = [];
  const open = () => {
    const socket: any = { onopen: null, onmessage: null, onclose: null, sent: [] as any[], send(d: string) { socket.sent.push(JSON.parse(d)); }, close() { socket.closed = true; } };
    sockets.push(socket);
    return socket;
  };
  const stop = watchSupportChat('wss://live.test/v1/graphql/ws', 'pk_test_abc', 'inst_1', (c) => pushes.push(c), open, 5);
  assert.equal(sockets.length, 1);
  sockets[0].onopen();
  sockets[0].onclose();
  await new Promise((r) => setTimeout(r, 40));
  assert.equal(sockets.length, 2, 'it connected again after the drop');
  sockets[1].onopen();
  assert.equal(sockets[1].sent[0].type, 'connection_init');
  sockets[1].onmessage({ data: JSON.stringify({ type: 'connection_ack' }) });
  sockets[1].onmessage({ data: JSON.stringify({ id: '1', type: 'next', payload: { data: { myChat: { id: 'c1', status: 'assigned', messages: [], call: { id: 'k9', status: 'ringing', startedBy: 'agent' } } } } }) });
  assert.deepEqual(pushes.at(-1).call, { id: 'k9', status: 'ringing', startedBy: 'agent' });
  stop();
  sockets[1].onclose();
  await new Promise((r) => setTimeout(r, 40));
  assert.equal(sockets.length, 2, 'stopping ends the retries');
});
