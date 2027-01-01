import test from 'node:test';
import assert from 'node:assert/strict';
import { FtEngageChat, MemoryStorage } from '../src/index.ts';

const tick = (ms = 0) => new Promise((r) => setTimeout(r, ms));

/** A tiny /v1/chat server with the real one's rules: sessions, clientId de-duplication, seqs, ending, uploads. */
const server = (opts: { paused?: boolean; offline?: () => boolean; expireOnce?: boolean; conduct?: unknown } = {}) => {
  const messages: any[] = [];
  const puts: string[] = [];
  let conversation: any = null;
  let expired = Boolean(opts.expireOnce);
  let sessions = 0;
  const conv = () => conversation;
  const reply = (status: number, body: unknown) => ({ status, json: async () => body });
  const fetch = async (url: string, init: any = {}) => {
    if (opts.offline?.()) throw new Error('offline');
    const u = new URL(url, 'https://api.test');
    const body = init.body && typeof init.body === 'string' ? JSON.parse(init.body) : {};
    if (u.hostname === 'storage.test') {
      puts.push(u.pathname);
      return reply(200, {});
    }
    if (u.pathname === '/v1/chat/session') {
      sessions += 1;
      if (opts.paused) return reply(402, { error: 'chat_paused', state: 'paused' });
      return reply(200, { token: `cs1.t${sessions}`, expiresAt: new Date(Date.now() + 3600_000).toISOString(), state: 'trial', theme: { accent: '#0E7C66', teamName: 'Acme', avatarUrl: null, greeting: 'Hi!' }, options: { dataSaver: false, blockScreenshots: false }, conversations: conv() ? [conv()] : [] });
    }
    if (expired && u.pathname !== '/v1/chat/session') {
      expired = false;
      return reply(401, { error: 'chat_session_expired' });
    }
    if (u.pathname === '/v1/chat/messages' && init.method === 'POST') {
      if (conv()?.state === 'ended' && body.conversationId === conv().id) return reply(409, { error: 'chat_ended' });
      if (!conv() || conv().state === 'ended') conversation = { id: `c${Math.random()}`, state: 'bot', agentName: null, lastSeq: 0, customerReadSeq: 0, agentReadSeq: 0, customerDeliveredSeq: 0, endedBy: null, endedAt: null, rating: null, createdAt: new Date().toISOString(), call: null };
      const again = messages.find((m) => m.clientId === body.clientId);
      if (again) return reply(200, { conversation: conv(), messages: [again] });
      conversation.lastSeq += 1;
      const m = { id: `m${conversation.lastSeq}`, seq: conversation.lastSeq, kind: body.kind, author: 'customer', authorName: null, body: body.body, replyTo: body.replyTo ?? null, attachment: body.attachment ?? null, masked: false, deleted: false, meta: null, clientId: body.clientId, at: new Date().toISOString(), conversationId: conv().id };
      messages.push(m);
      return reply(200, { conversation: conv(), messages: [m], ...(opts.conduct ? { conduct: opts.conduct } : {}) });
    }
    if (u.pathname === '/v1/chat/messages') return reply(200, { conversation: conv(), messages: messages.filter((m) => m.seq > Number(u.searchParams.get('since') ?? 0)) });
    if (u.pathname === '/v1/chat/uploads') {
      if (!conv()) conversation = { id: 'c-up', state: 'bot', lastSeq: 0, customerReadSeq: 0, agentReadSeq: 0, customerDeliveredSeq: 0, endedBy: null, endedAt: null, rating: null, createdAt: '', call: null, agentName: null };
      return reply(201, { conversationId: conv().id, key: `chat/p/${conv().id}/f.jpg`, url: 'https://storage.test/put/f.jpg' });
    }
    if (u.pathname === '/v1/chat/end') {
      conversation = { ...conv(), state: 'ended', endedBy: 'customer', endedAt: new Date().toISOString() };
      return reply(200, { conversation: conv() });
    }
    if (u.pathname === '/v1/chat/rating') return reply(200, { conversation: { ...conv(), rating: body.rating } });
    if (u.pathname === '/v1/chat/media') return reply(200, { url: 'https://storage.test/get/f.jpg', expiresIn: 900 });
    return reply(404, { error: 'not_found' });
  };
  return { fetch, messages, puts, get sessions() { return sessions; } };
};

test('offline: a message shows at once with a clock, survives a restart, and is stored once when back online', async () => {
  let down = true;
  const s = server({ offline: () => down });
  const storage = new MemoryStorage();
  const chat = await FtEngageChat.start({ chatKey: 'ck_test_x', endpoint: 'https://api.test', storage, fetch: s.fetch as any });
  await tick();
  chat.send('My transfer failed');
  await tick();
  assert.equal(chat.snapshot.status, 'offline');
  assert.equal(chat.snapshot.messages.at(-1)?.pending, true);
  assert.ok((await storage.get('chat.outbox'))?.includes('My transfer failed'), 'queued on the device');

  down = false;
  const again = await FtEngageChat.start({ chatKey: 'ck_test_x', endpoint: 'https://api.test', storage, fetch: s.fetch as any });
  assert.equal(again.snapshot.messages.at(-1)?.body, 'My transfer failed', 'shown straight from the cache');
  await tick(10);
  assert.equal(s.messages.length, 1, 'sent once');
  assert.equal(again.snapshot.status, 'ready');
  assert.equal(again.snapshot.messages.at(-1)?.pending, undefined);
  assert.equal(await storage.get('chat.outbox'), '[]');
  chat.dispose();
  again.dispose();
});

test('a paused company shows the paused state and nothing is sent', async () => {
  const s = server({ paused: true });
  const chat = await FtEngageChat.start({ chatKey: 'ck_test_x', endpoint: 'https://api.test', fetch: s.fetch as any });
  await tick();
  assert.equal(chat.snapshot.status, 'paused');
  chat.send('hello?');
  await tick();
  assert.equal(s.messages.length, 0);
  chat.dispose();
});

test('an expired session is renewed once and the request retried', async () => {
  const s = server({ expireOnce: true });
  const chat = await FtEngageChat.start({ chatKey: 'ck_test_x', endpoint: 'https://api.test', fetch: s.fetch as any });
  await tick();
  chat.send('hi');
  await tick(10);
  assert.equal(s.messages.length, 1);
  assert.equal(s.sessions, 2);
  chat.dispose();
});

test('pictures go straight to storage, then the message points at them', async () => {
  const s = server();
  const chat = await FtEngageChat.start({ chatKey: 'ck_test_x', endpoint: 'https://api.test', fetch: s.fetch as any });
  await tick();
  chat.sendMedia('image', new Uint8Array([1, 2, 3]), 'image/jpeg', { w: 4, h: 3, thumb: 'aGk=' }, 'receipt');
  await tick(10);
  assert.deepEqual(s.puts, ['/put/f.jpg']);
  const sent = s.messages[0];
  assert.equal(sent.kind, 'image');
  assert.equal(sent.attachment.key, 'chat/p/c-up/f.jpg');
  assert.equal(sent.attachment.w, 4);
  assert.equal(await chat.mediaUrl(sent.attachment.key), 'https://storage.test/get/f.jpg');
  chat.dispose();
});

test('ending locks the chat; a new chat starts on the next message and the old one moves to earlier chats', async () => {
  const s = server();
  const chat = await FtEngageChat.start({ chatKey: 'ck_test_x', endpoint: 'https://api.test', fetch: s.fetch as any });
  await tick();
  chat.send('first');
  await tick(10);
  const firstId = chat.snapshot.conversation!.id;
  await chat.end();
  assert.equal(chat.snapshot.conversation?.state, 'ended');
  chat.send('ignored while ended');
  await tick();
  assert.equal(s.messages.length, 1, 'locked');
  await chat.rate(5, 'great');
  assert.equal(chat.snapshot.conversation?.rating, 5);
  chat.startNewChat();
  assert.equal(chat.snapshot.earlier[0]?.id, firstId);
  chat.send('second chat');
  await tick(10);
  assert.notEqual(chat.snapshot.conversation?.id, firstId);
  chat.dispose();
});

test('live: the socket signs in with the session token, then catch-up, agent typing, read ticks and new messages arrive', async () => {
  const s = server();
  const sent: any[] = [];
  let push: (m: unknown) => void = () => undefined;
  const openSocket = () => {
    const ws: any = { onopen: null, onmessage: null, onclose: null, close() {}, send(d: string) {
      const m = JSON.parse(d);
      sent.push(m);
      if (m.type === 'connection_init') setTimeout(() => ws.onmessage({ data: JSON.stringify({ type: 'connection_ack' }) }));
      if (m.type === 'subscribe' && m.payload.query.includes('chatEvents')) push = (data) => ws.onmessage({ data: JSON.stringify({ id: m.id, type: 'next', payload: { data: { chatEvents: data } } }) });
      if (m.type === 'subscribe' && m.payload.query.includes('chatTyping')) setTimeout(() => ws.onmessage({ data: JSON.stringify({ id: m.id, type: 'next', payload: { data: { chatTyping: true } } }) }));
    } };
    setTimeout(() => ws.onopen());
    return ws;
  };
  const chat = await FtEngageChat.start({ chatKey: 'ck_test_x', endpoint: 'https://api.test', liveEndpoint: 'wss://live.test/v1/graphql/ws', fetch: s.fetch as any, openSocket: openSocket as any });
  await tick();
  chat.send('hello');
  await tick(10);
  chat.show();
  await tick(10);
  assert.equal(sent[0].payload.chatToken.startsWith('cs1.'), true, 'never a key on the socket');
  push({ type: 'typing', side: 'agent', name: 'Ada', on: true });
  assert.equal(chat.snapshot.agentTyping, 'Ada');
  push({ type: 'message', message: { id: 'a1', seq: 2, kind: 'text', author: 'agent', authorName: 'Ada', body: 'On it', replyTo: 'm1', attachment: null, masked: false, deleted: false, meta: null, clientId: null, at: new Date().toISOString() } });
  assert.equal(chat.snapshot.agentTyping, null, 'their message ends their typing');
  assert.equal(chat.snapshot.messages.at(-1)?.body, 'On it');
  push({ type: 'cursor', customerDeliveredSeq: 2, customerReadSeq: 2, agentReadSeq: 1 });
  assert.equal(chat.snapshot.conversation?.agentReadSeq, 1, 'the customer sees their message was read');
  chat.typing();
  await tick(5);
  assert.ok(sent.some((m) => m.payload?.query?.includes('chatTyping')));
  chat.dispose();
});

test('a reply to a message still sending points at its stored copy, and a message the server refuses for good leaves the queue', async () => {
  const sent: Array<Record<string, unknown>> = [];
  let seq = 0;
  const conv = { id: 'c1', state: 'agent', lastSeq: 0, customerReadSeq: 0, agentReadSeq: 0, customerDeliveredSeq: 0 };
  const chat = await FtEngageChat.start({
    chatKey: 'ck_test_x',
    endpoint: 'https://api.test',
    fetch: async (url, init) => {
      const path = new URL(url).pathname;
      const body = init?.body ? JSON.parse(String(init.body)) : {};
      if (path === '/v1/chat/session') return { status: 200, text: async () => JSON.stringify({ token: 't', expiresAt: new Date(Date.now() + 3600_000).toISOString(), state: 'trial', theme: {}, options: {}, conversations: [] }) };
      if (path === '/v1/chat/messages' && init?.method === 'POST') {
        sent.push(body);
        if (body.body === 'x'.repeat(10)) return { status: 400, text: async () => JSON.stringify({ error: 'too_long' }) };
        seq += 1;
        return { status: 200, text: async () => JSON.stringify({ conversation: { ...conv, lastSeq: seq }, messages: [{ id: `00000000-0000-4000-8000-00000000000${seq}`, seq, kind: 'text', author: 'customer', body: body.body, clientId: body.clientId, replyTo: body.replyTo ?? null, at: new Date().toISOString() }] }) };
      }
      return { status: 200, text: async () => '{}' };
    },
  });
  chat.send('first');
  const pendingId = chat.snapshot.messages[0]!.id;
  chat.send('quoting the first', { replyTo: pendingId });
  chat.send('x'.repeat(10));
  chat.send('after the refused one');
  for (let i = 0; i < 20 && sent.length < 4; i++) await new Promise((r) => setTimeout(r, 5));
  await new Promise((r) => setTimeout(r, 5));
  assert.equal(sent[1]!.replyTo, '00000000-0000-4000-8000-000000000001');
  assert.deepEqual(chat.snapshot.messages.map((m) => m.body), ['first', 'quoting the first', 'after the refused one', 'x'.repeat(10)]);
  assert.equal(chat.snapshot.messages.at(-1)?.failed, true);
  assert.equal(chat.snapshot.error, 'too_long');
  assert.ok(chat.snapshot.messages.every((m) => !m.pending));
  chat.dispose();
});

test('screen sharing in the engine: an ask, agreeing, a frame, a point and stopping', async () => {
  const calls: string[] = [];
  const conv = { id: 'c1', state: 'agent', lastSeq: 1, customerReadSeq: 0, agentReadSeq: 0, customerDeliveredSeq: 0 };
  const chat = await FtEngageChat.start({
    chatKey: 'ck_test_x',
    endpoint: 'https://api.test',
    fetch: async (url, init) => {
      const path = new URL(url).pathname;
      const body = init?.body ? JSON.parse(String(init.body)) : {};
      if (path.startsWith('/v1/chat/screen')) calls.push(`${path} ${body.action ?? body.frame}`);
      if (path === '/v1/chat/session') return { status: 200, text: async () => JSON.stringify({ token: 't', expiresAt: new Date(Date.now() + 3600_000).toISOString(), state: 'trial', theme: {}, options: {}, conversations: [conv] }) };
      if (path === '/v1/chat/messages') return { status: 200, text: async () => JSON.stringify({ conversation: conv, messages: [] }) };
      return { status: 200, text: async () => '{}' };
    },
  });
  await new Promise((r) => setTimeout(r, 5));
  assert.equal(await chat.sendScreenFrame('data:image/png;base64,AA=='), false, 'nothing is sent before the customer agrees');
  chat.debugLiveEvent({ type: 'screen', action: 'ask', data: 'Ada' });
  assert.equal(chat.snapshot.screen, 'asked');
  assert.equal(chat.snapshot.screenAskedBy, 'Ada');
  await chat.answerScreenShare(true);
  assert.equal(chat.snapshot.screen, 'on');
  assert.equal(await chat.sendScreenFrame('data:image/png;base64,AA=='), true);
  chat.debugLiveEvent({ type: 'screen', action: 'point', data: '0.5000,0.2500' });
  assert.deepEqual([chat.snapshot.point?.x, chat.snapshot.point?.y], [0.5, 0.25]);
  await chat.stopScreenShare();
  assert.equal(chat.snapshot.screen, null);
  assert.deepEqual(calls, ['/v1/chat/screen accept', '/v1/chat/screen/frame data:image/png;base64,AA==', '/v1/chat/screen stop']);
  chat.dispose();
});

test('the notification switch is sent with the session and remembered; the AI types as "AI assistant"', async () => {
  const bodies: any[] = [];
  const s = server();
  const fetch = async (url: string, init: any = {}) => {
    if (url.endsWith('/v1/chat/session')) bodies.push(JSON.parse(init.body));
    return s.fetch(url, init);
  };
  const storage = new MemoryStorage();
  const chat = await FtEngageChat.start({ chatKey: 'ck_test_x', endpoint: 'https://api.test', storage, fetch: fetch as any });
  await tick(5);
  assert.equal(chat.snapshot.notify, true);
  assert.equal(bodies.at(-1).notify, true);
  await chat.setNotifications(false);
  assert.equal(chat.snapshot.notify, false);
  assert.equal(bodies.at(-1).notify, false);
  chat.send('Hello');
  await tick(5);
  chat.debugLiveEvent({ type: 'typing', side: 'agent', name: null, on: true });
  assert.equal(chat.snapshot.agentTyping, 'AI assistant');
  chat.debugLiveEvent({ type: 'message', message: { id: 'm9', seq: 9, kind: 'text', author: 'bot', authorName: null, body: 'Hi', replyTo: null, attachment: null, masked: false, deleted: false, meta: null, clientId: null, at: new Date().toISOString() } });
  assert.equal(chat.snapshot.agentTyping, null, 'the answer clears it');
  chat.dispose();
  const again = await FtEngageChat.start({ chatKey: 'ck_test_x', endpoint: 'https://api.test', storage, fetch: fetch as any });
  assert.equal(again.snapshot.notify, false, 'remembered on the device');
  again.dispose();
});

test('the widget styles take every colour from the server palette, and ignore a malformed one', async () => {
  const { css } = await import('../src/chat_widget/styles.ts');
  const mode = (header: string) => ({ background: '#F5F6F8', header, onHeader: '#FFFFFF', accent: header, onAccent: '#FFFFFF', mine: '#F8E4EC', onMine: '#0A0B0E', theirs: '#FFFFFF', onTheirs: '#0A0B0E', muted: '#5A606B', tick: '#A1265A', link: '#A1265A' });
  const out = css({ accent: '#C02E6B', colors: { light: mode('#C02E6B'), dark: mode('#5A1532') } });
  assert.match(out, /--header: #C02E6B; --on-header: #FFFFFF;/);
  assert.match(out, /prefers-color-scheme: dark\) \{ :host \{[^}]*--header: #5A1532/);
  const bad = css({ accent: '#C02E6B', colors: { light: { ...mode('#C02E6B'), header: 'red;}*{x:y' }, dark: mode('#5A1532') } as any });
  assert.ok(!bad.includes('red;}'), 'nothing unsafe reaches the stylesheet');
  assert.match(css({ accent: null }), /--accent: #0e7c66/);
});

test('foul language brings a conduct notice with the reply, and it is cleared once seen', async () => {
  const s = server({ conduct: { level: 'warning', strikes: 1, text: 'Warning 1 of 2.' } });
  const chat = await FtEngageChat.start({ chatKey: 'ck_test_x', endpoint: 'https://api.test', storage: new MemoryStorage(), fetch: s.fetch as any });
  await tick();
  assert.equal(chat.snapshot.conduct ?? null, null, 'nothing before a message');
  chat.send('this is rubbish');
  await tick(10);
  assert.deepEqual(chat.snapshot.conduct, { level: 'warning', strikes: 1, text: 'Warning 1 of 2.' });
  chat.dismissConduct();
  assert.equal(chat.snapshot.conduct, null);
  chat.dispose();
});

test('a refused upload is marked failed, not retried, and what is queued behind it still goes', async () => {
  const s = server();
  let uploads = 0;
  const chat = await FtEngageChat.start({
    chatKey: 'ck_test_x',
    endpoint: 'https://api.test',
    fetch: (async (url: string, init: any) => {
      if (new URL(url).pathname !== '/v1/chat/uploads') return s.fetch(url, init);
      uploads += 1;
      return { status: 403, json: async () => ({ error: 'attachments_off' }) };
    }) as any,
  });
  await tick();
  chat.sendMedia('image', new Uint8Array(4), 'image/jpeg');
  chat.send('after the picture');
  await tick(20);
  assert.equal(uploads, 1);
  assert.deepEqual(s.messages.map((m) => m.body), ['after the picture']);
  const failed = chat.snapshot.messages.filter((m) => m.failed);
  assert.equal(failed.length, 1);
  assert.equal(failed[0]!.kind, 'image');
  assert.ok(!failed[0]!.pending);
  assert.equal(chat.snapshot.status, 'ready');
  await chat.remove(failed[0]!.id);
  assert.ok(chat.snapshot.messages.every((m) => !m.failed));
  chat.dispose();
});

test('an upload says how far it has got, in steps, and stops saying once sent', async () => {
  const s = server();
  const seen: number[] = [];
  const chat = await FtEngageChat.start({
    chatKey: 'ck_test_x',
    endpoint: 'https://api.test',
    fetch: s.fetch as any,
    put: async (url, _headers, _body, onSent) => {
      for (const f of [0.02, 0.51, 0.52, 1]) onSent(f);
      s.puts.push(new URL(url).pathname);
      return 200;
    },
  });
  chat.subscribe((snap) => {
    if (snap.upload && snap.upload.percent !== seen.at(-1)) seen.push(snap.upload.percent);
  });
  await tick();
  chat.sendMedia('image', new Uint8Array(4), 'image/jpeg');
  await tick(10);
  assert.deepEqual(seen, [0, 50, 100]);
  assert.equal(chat.snapshot.upload, null);
  assert.equal(s.messages.length, 1);
  chat.dispose();
});
