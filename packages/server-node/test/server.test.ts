import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { EngageApiError, EngageConfigError, FtEngageServer, eventIdFrom, issueIdFrom, signIdentity, userHash } from '../src/index.ts';

type Call = { method: string; url: string; headers: Record<string, string>; body: unknown };

const fake = (answers: Array<[number, unknown]>) => {
  const calls: Call[] = [];
  const fetch = async (url: string, init: { method: string; headers: Record<string, string>; body?: string }) => {
    calls.push({ method: init.method, url, headers: init.headers, body: init.body ? JSON.parse(init.body) : undefined });
    const [status, body] = answers.shift() ?? [200, {}];
    return { status, text: async () => (typeof body === 'string' ? body : JSON.stringify(body)) };
  };
  const waits: number[] = [];
  const client = new FtEngageServer({ secretKey: 'sk_test_abcdefghijklmnopqrstuvwxyz012345', endpoint: 'https://api.example.com/', fetch, sleep: async (ms) => void waits.push(ms) });
  return { client, calls, waits };
};

test('the identity hash matches the shared vectors', () => {
  const { cases } = JSON.parse(readFileSync(new URL('../../contracts/fixtures/identity_hash_vectors.json', import.meta.url), 'utf8'));
  for (const c of cases) assert.equal(userHash(c.secret, c.userId, c.expiresAt), c.userHash);
  const signed = signIdentity('idk_test_0123456789abcdef', 'user_1001', 3600, new Date('2026-12-31T23:00:00Z'));
  assert.equal(signed.userHashExpiresAt, 1798761600);
  assert.equal(signed.userHash, cases[1].userHash);
});

test('event ids from your own records are stable and valid', () => {
  assert.equal(eventIdFrom('order:991:shipped'), eventIdFrom('order:991:shipped'));
  assert.notEqual(eventIdFrom('order:991:shipped'), eventIdFrom('order:992:shipped'));
  assert.match(eventIdFrom('x'), /^evt_[0-9a-f]{40}$/);
});

test('a public key or a bad endpoint is refused before anything is sent', () => {
  assert.throws(() => new FtEngageServer({ secretKey: 'pk_test_abc', endpoint: 'https://api.example.com' }), EngageConfigError);
  assert.throws(() => new FtEngageServer({ secretKey: 'sk_test_abc', endpoint: 'api.example.com' }), EngageConfigError);
});

test('events go in batches of 50 with the secret key, and rejections keep their place', async () => {
  const { client, calls } = fake([
    [200, { accepted: 49, duplicates: 0, rejected: [{ index: 3, eventId: 'evt_x', errors: ['bad'] }] }],
    [200, { accepted: 10, duplicates: 2, rejected: [{ index: 1, errors: ['bad'] }] }],
  ]);
  const events = Array.from({ length: 62 }, (_, i) => ({ eventId: eventIdFrom(`o${i}`), name: 'order.shipped', installId: 'inst_00000001', userId: 'user_1001', at: new Date('2026-11-30T10:00:00Z'), props: { carrier: 'dhl' } }));
  const r = await client.track(events);
  assert.equal(calls.length, 2);
  assert.equal(calls[0]!.url, 'https://api.example.com/v1/events');
  assert.equal(calls[0]!.headers.authorization, 'Bearer sk_test_abcdefghijklmnopqrstuvwxyz012345');
  assert.equal((calls[0]!.body as { events: unknown[] }).events.length, 50);
  assert.deepEqual((calls[1]!.body as { events: Array<{ at: string }> }).events[0]!.at, '2026-11-30T10:00:00.000Z');
  assert.deepEqual(r, { accepted: 59, duplicates: 2, rejected: [{ index: 3, eventId: 'evt_x', errors: ['bad'] }, { index: 51, errors: ['bad'] }] });
});

test('a batch with no valid events reports the rejections instead of throwing', async () => {
  const { client } = fake([[422, { error: 'no_valid_events', accepted: 0, duplicates: 0, rejected: [{ index: 0, errors: ['name'] }] }]]);
  const r = await client.track([{ eventId: 'evt_00000001', name: 'Bad Name', installId: 'inst_00000001' }]);
  assert.deepEqual(r.rejected, [{ index: 0, errors: ['name'] }]);
});

test('identify, consent, erase, portal sessions and reads use the right routes', async () => {
  const { client, calls } = fake([[200, { linked: true }], [200, {}], [204, ''], [201, { code: 'c', url: 'https://console.example.com/portal?code=c', codeExpiresAt: 'x', sessionMinutes: 60, role: 'viewer' }], [200, { person: { userId: 'a b' } }], [200, { people: [] }]]);
  await client.identify({ installId: 'inst_00000001', userId: 'user_42', email: 'ada@example.com', consent: { email: 'granted' } });
  await client.setConsent('user_42', 'whatsapp', 'denied');
  await client.erasePerson('user_42');
  const session = await client.portalSession({ userLabel: 'ada@yourcompany.example', role: 'viewer', sessionMinutes: 60 });
  await client.person('a b');
  await client.get('/v1/people', { q: 'user_1', limit: 20, missing: undefined });
  assert.deepEqual(calls.map((c) => `${c.method} ${c.url.replace('https://api.example.com', '')}`), [
    'POST /v1/identify',
    'PUT /v1/people/user_42/consent/whatsapp',
    'DELETE /v1/people/user_42',
    'POST /v1/portal/sessions',
    'GET /v1/people/a%20b',
    'GET /v1/people?q=user_1&limit=20',
  ]);
  assert.deepEqual(calls[1]!.body, { status: 'denied' });
  assert.equal(session.url, 'https://console.example.com/portal?code=c');
});

test('server errors and rate limits are retried with backoff, other errors are not', async () => {
  const a = fake([[503, { error: 'unavailable' }], [429, { error: 'rate_limited' }], [200, { accepted: 1, duplicates: 0, rejected: [] }]]);
  assert.equal((await a.client.track([{ eventId: 'evt_00000001', name: 'a.b', installId: 'inst_00000001' }])).accepted, 1);
  assert.deepEqual(a.waits, [250, 500]);
  const b = fake([[400, { error: 'invalid_identify', details: ['userId'] }]]);
  await assert.rejects(b.client.identify({ installId: 'inst_00000001', userId: '' }), (e: unknown) => e instanceof EngageApiError && e.status === 400 && e.code === 'invalid_identify');
  assert.equal(b.calls.length, 1);
  const c = fake([[429, { error: 'quota_exceeded' }]]);
  await assert.rejects(c.client.erasePerson('x'), (e: unknown) => e instanceof EngageApiError && e.code === 'quota_exceeded');
  const d = fake([[502, '<html>bad gateway</html>'], [502, '<html>bad gateway</html>'], [502, '<html>bad gateway</html>']]);
  await assert.rejects(d.client.person('x'), (e: unknown) => e instanceof EngageApiError && e.status === 502 && e.code === 'invalid_response');
  assert.equal(d.calls.length, 3);
});

test('it works against a real HTTP server with the built-in fetch', async () => {
  const server = createServer((req, res) => {
    let body = '';
    req.on('data', (c) => (body += c));
    req.on('end', () => {
      res.writeHead(200, { 'content-type': 'application/json' });
      res.end(JSON.stringify({ seen: { method: req.method, url: req.url, auth: req.headers.authorization, body: JSON.parse(body || '{}') } }));
    });
  });
  await new Promise<void>((r) => server.listen(0, '127.0.0.1', r));
  const port = (server.address() as { port: number }).port;
  try {
    const client = new FtEngageServer({ secretKey: 'sk_test_abcdefghijklmnopqrstuvwxyz012345', endpoint: `http://127.0.0.1:${port}` });
    const r = (await client.request('POST', '/v1/identify', { installId: 'inst_00000001', userId: 'u' })) as { seen: Record<string, unknown> };
    assert.deepEqual(r.seen, { method: 'POST', url: '/v1/identify', auth: 'Bearer sk_test_abcdefghijklmnopqrstuvwxyz012345', body: { installId: 'inst_00000001', userId: 'u' } });
  } finally {
    server.close();
  }
});

test('a server reports the real reason for a request, with a stable id so retries are safe', async () => {
  const { client, calls } = fake([[200, { ok: true, issue: 'i1', misleading: true, contacted: [], spike: false }]]);
  const result = await client.reportIssue({ kind: 'sign_in_failed', reason: 'upstream_timeout', requestId: 'req_7f3a91', userId: 'ada', httpStatus: 504, at: new Date('2026-12-01T09:30:01Z') });
  assert.equal(result.misleading, true);
  const [call] = calls;
  assert.equal(call!.url, 'https://api.example.com/v1/issues');
  assert.deepEqual(call!.body, {
    issueId: issueIdFrom('request:req_7f3a91:sign_in_failed'),
    kind: 'sign_in_failed',
    reason: 'upstream_timeout',
    requestId: 'req_7f3a91',
    userId: 'ada',
    httpStatus: 504,
    at: '2026-12-01T09:30:01.000Z',
  });
  assert.match(issueIdFrom('x'), /^iss_[0-9a-f]{40}$/);
  assert.throws(() => client.reportIssue({ kind: 'app_error' }), EngageConfigError);
});

test('revenue is sent beside the props in the smallest unit, and is checked before anything is sent', async () => {
  const { client, calls } = fake([[200, { accepted: 2, duplicates: 0, rejected: [] }]]);
  const event = { eventId: 'evt_00000001', name: 'purchase.completed', installId: 'inst_00000001' };
  await client.track([{ ...event, revenue: { amount: 250000, currency: 'NGN' } }, { ...event, eventId: 'evt_00000002' }]);
  const sent = (calls[0]!.body as { events: Array<Record<string, unknown>> }).events;
  assert.deepEqual(sent[0]!.revenue, { amount: 250000, currency: 'NGN' });
  assert.deepEqual(sent[0]!.props, {});
  assert.equal('revenue' in sent[1]!, false);
  const many = Array.from({ length: 51 }, () => ({ ...event }));
  for (const revenue of [{ amount: -1, currency: 'NGN' }, { amount: 12.5, currency: 'NGN' }, { amount: 1e12 + 1, currency: 'NGN' }, { amount: 100, currency: 'naira' }, { amount: 100, currency: 'ngn' }]) {
    await assert.rejects(client.track([...many, { ...event, revenue }]), EngageConfigError);
  }
  assert.equal(calls.length, 1);
});
