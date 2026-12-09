import { execFileSync } from 'node:child_process';
import { validateBatch, validateEvent, validateIdentify, validateRegister, validateReplay, validateUnlink, validateAttributionInstall, validateIssue, validateChatSessionRequest, validateChatSend, validateChatRating } from '@ft-engage/contracts';
import { FtEngageChat } from '../../js/src/index.ts';

const dart = execFileSync('dart', ['run', 'tool/emit_samples.dart'], {
  cwd: new URL('../../core/', import.meta.url),
  encoding: 'utf8',
});

/** The web chat engine against a stand-in server: every request body it sends becomes a sample. */
const jsChatSamples = async () => {
  const lines = [];
  let seq = 0;
  const conv = (n) => ({ id: '5b1c2d3e-0000-4000-8000-000000000001', state: 'agent', agentName: 'Ada', lastSeq: n, customerReadSeq: 0, agentReadSeq: 0, customerDeliveredSeq: n, endedBy: null, endedAt: null, rating: null, createdAt: '2026-12-08T10:00:00.000Z', call: null });
  const chat = await FtEngageChat.start({
    chatKey: 'ck_test_abcdefghijklmnopqrstuvwxyz0123',
    endpoint: 'https://api.example.com',
    installId: 'inst_k3j4h5g6f7d8',
    fetch: async (url, init) => {
      const path = new URL(url).pathname;
      const body = init?.body && typeof init.body === 'string' ? JSON.parse(init.body) : null;
      const reply = (status, value) => ({ status, text: async () => JSON.stringify(value) });
      if (path === '/v1/chat/session') {
        lines.push(JSON.stringify({ kind: 'chatsession_request', payload: body }));
        return reply(200, { token: 'cs1.p.s', expiresAt: new Date(Date.now() + 3600_000).toISOString(), state: 'trial', trialEndsAt: null, theme: { accent: null, teamName: null, avatarUrl: null, greeting: null }, options: { dataSaver: false, blockScreenshots: false }, conversations: [] });
      }
      if (path === '/v1/chat/rating') {
        lines.push(JSON.stringify({ kind: 'chatrating', payload: body }));
        return reply(200, { conversation: { ...conv(seq), state: 'ended', rating: body.rating } });
      }
      if (path === '/v1/chat/end') return reply(200, { conversation: { ...conv(seq), state: 'ended', endedBy: 'customer', endedAt: new Date().toISOString() } });
      if (path === '/v1/chat/uploads') return reply(201, { conversationId: conv(seq).id, key: `chat/p1/${conv(seq).id}/a${seq}.bin`, url: 'https://storage.example/put' });
      if (url.startsWith('https://storage.example')) return reply(200, {});
      if (path === '/v1/chat/messages' && init?.method === 'POST') {
        lines.push(JSON.stringify({ kind: 'chatsend', payload: body }));
        seq += 1;
        return reply(200, { conversation: conv(seq), messages: [{ id: `6c2d3e4f-0000-4000-8000-00000000000${seq}`, seq, kind: body.kind, author: 'customer', authorName: null, body: body.body, replyTo: body.replyTo ?? null, attachment: null, masked: false, deleted: false, meta: null, clientId: body.clientId, at: new Date().toISOString() }] });
      }
      return reply(200, { conversation: conv(seq), messages: [] });
    },
  });
  chat.send('My transfer failed');
  chat.send('₦25,000', { replyTo: chat.snapshot.messages[0].id });
  chat.sendMedia('image', new Uint8Array(4), 'image/jpeg', { mime: 'image/jpeg', w: 1200, h: 1600, thumb: '/9j/4AAQSkZJRgABAQ==' });
  chat.sendMedia('voice', new Uint8Array(4), 'audio/webm', { mime: 'audio/webm', durationMs: 14000, waveform: [4, 20, 60, 100] });
  for (let i = 0; i < 50 && chat.snapshot.messages.some((m) => m.pending); i++) await new Promise((r) => setTimeout(r, 5));
  await chat.setNotifications(false);
  await chat.end();
  await chat.rate(5, 'Quick help, thanks');
  await chat.rate(2);
  chat.dispose();
  return lines;
};

const output = [...dart.split('\n'), ...(await jsChatSamples())].join('\n');

let checked = 0;
for (const line of output.split('\n').filter(Boolean)) {
  const { kind, payload } = JSON.parse(line);
  const results = [];
  if (kind === 'register') results.push(validateRegister(payload));
  else if (kind === 'identify') results.push(validateIdentify(payload));
  else if (kind === 'replay') results.push(validateReplay(payload));
  else if (kind === 'unlink') results.push(validateUnlink(payload));
  else if (kind === 'attribution') results.push(validateAttributionInstall(payload));
  else if (kind === 'issue') results.push(validateIssue(payload));
  else if (kind === 'chatsession_request') results.push(validateChatSessionRequest(payload));
  else if (kind === 'chatsend') results.push(validateChatSend(payload));
  else if (kind === 'chatrating') results.push(validateChatRating(payload));
  else {
    results.push(validateBatch(payload));
    for (const event of payload.events) results.push(validateEvent(event));
  }
  for (const result of results) {
    if (!result.valid) {
      console.error(`SDK output does not match the contract (${kind}):`, result.errors, payload);
      process.exit(1);
    }
    checked += 1;
  }
}
if (checked === 0) {
  console.error('no samples were produced');
  process.exit(1);
}
console.log(`wire check: ${checked} SDK payloads match the contracts`);
