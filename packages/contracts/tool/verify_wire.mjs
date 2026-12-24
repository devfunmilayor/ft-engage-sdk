import { execFileSync } from 'node:child_process';
import { validateBatch, validateEvent, validateIdentify, validateRegister, validateReplay, validateUnlink, validateAttributionInstall, validateIssue, validateChatSessionRequest, validateChatSend, validateChatRating, validateReplayFrame, validateAttributionOpen, validateInboxAction, validateConsentRecord, validateIntegrity } from '@ft-engage/contracts';
import { FtEngage, FtEngageChat } from '../../js/src/index.ts';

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

/** The web client, the same way: identity, events, replay with its pictures, links, inbox, consent and integrity. */
const jsClientSamples = async () => {
  const lines = [];
  const kinds = {
    '/v1/register': 'register',
    '/v1/identify': 'identify',
    '/v1/logout': 'unlink',
    '/v1/events': 'batch',
    '/v1/replay': 'replay',
    '/v1/replay/frames': 'replayframe',
    '/v1/attribution/open': 'attribution_open',
    '/v1/inbox/read': 'inboxaction',
    '/v1/inbox/delete': 'inboxaction',
    '/v1/consent': 'consentrecord',
    '/v1/integrity': 'integrity',
  };
  const engage = await FtEngage.init({
    publicKey: 'pk_test_abcdefghijklmnopqrstuvwxyz012345',
    endpoint: 'https://api.example.com',
    platform: 'web',
    appId: 'wallet.example.com',
    frames: {},
    sync: false,
    encrypt: false,
    inApp: false,
    flushIntervalMs: null,
    fetch: async (url, init) => {
      const path = new URL(url).pathname;
      if (kinds[path] && init.body) lines.push(JSON.stringify({ kind: kinds[path], payload: JSON.parse(init.body) }));
      const body = path === '/v1/integrity/challenge' ? { nonce: 'A'.repeat(43) } : {};
      return { status: 200, text: async () => JSON.stringify(body) };
    },
  });
  await engage.setPush('denied');
  await engage.identify('user_1', { email: 'ada@example.com' });
  engage.screen('Signup');
  engage.track('purchase.completed', { sku: 'data-5gb' }, { revenue: { amount: 250000, currency: 'NGN' } });
  engage.touched({ k: 'tap', x: 100, y: 200, dead: true });
  engage.touched({ k: 'swipe', x: 100, y: 600, x2: 100, y2: 200, d: 240 });
  await engage.frameTaken({ kind: 'image', mime: 'image/webp', data: 'A'.repeat(600_000), width: 480, height: 1040, hash: '00ff00ff00ff00ff' }, 'change');
  await engage.flush(true);
  await engage.handleLink('https://acme.links.example/offer');
  await engage.markInboxRead(['5b1c2d3e-0000-4000-8000-000000000001']);
  await engage.removeFromInbox(['5b1c2d3e-0000-4000-8000-000000000001']);
  await engage.recordConsent({ analytics: true }, { language: 'en' });
  await engage.checkIntegrity(true);
  await engage.logout();
  await engage.flush(true);
  return lines;
};

const output = [...dart.split('\n'), ...(await jsChatSamples()), ...(await jsClientSamples())].join('\n');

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
  else if (kind === 'replayframe') results.push(validateReplayFrame(payload));
  else if (kind === 'attribution_open') results.push(validateAttributionOpen(payload));
  else if (kind === 'inboxaction') results.push(validateInboxAction(payload));
  else if (kind === 'consentrecord') results.push(validateConsentRecord(payload));
  else if (kind === 'integrity') results.push(validateIntegrity(payload));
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
// A request an SDK stops sending would otherwise go unchecked without anyone noticing.
const seen = new Set(output.split('\n').filter(Boolean).map((line) => JSON.parse(line).kind));
const missing = ['register', 'identify', 'batch', 'unlink', 'replay', 'replayframe', 'attribution', 'attribution_open', 'issue', 'inboxaction', 'consentrecord', 'integrity', 'chatsession_request', 'chatsend', 'chatrating'].filter((kind) => !seen.has(kind));
if (missing.length) {
  console.error('no sample was produced for', missing.join(', '));
  process.exit(1);
}
console.log(`wire check: ${checked} SDK payloads match the contracts`);
