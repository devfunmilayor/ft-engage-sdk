import test from 'node:test';
import assert from 'node:assert/strict';
import { FtEngage, MemoryStorage, deepLinkFromBody } from '../src/index.ts';
import type { EngageDeepLink } from '../src/index.ts';

const OPENED = {
  ok: true,
  attributed: false,
  reengagement: true,
  deepLink: null,
  deepLinkValue: { route: '/cards/gold', params: { id: 'gold' }, source: 'meta', campaign: 'spring', link: 'lnk_1', deferred: false, method: 'click_id' },
};
const DEFERRED = {
  ok: true,
  attributed: true,
  source: 'meta',
  method: 'probable',
  confidence: 'probable',
  deepLink: null,
  deepLinkValue: { route: '/cards/gold', params: { id: 'gold' }, source: 'meta', campaign: 'spring', link: 'lnk_1', deferred: true, method: 'probable' },
};

interface Rig {
  engage: FtEngage;
  calls: Array<{ path: string; body: any }>;
  answers: Record<string, { status: number; body?: unknown }>;
  clock: { at: number };
  fail: { on: boolean };
  storage: MemoryStorage;
}

const rig = async (options: { storage?: MemoryStorage; requireConsent?: boolean; platform?: 'ios' | 'android' | 'web'; probableMatching?: boolean } = {}): Promise<Rig> => {
  const calls: Rig['calls'] = [];
  const answers: Rig['answers'] = {};
  const clock = { at: Date.parse('2026-12-10T12:00:00Z') };
  const fail = { on: false };
  const storage = options.storage ?? new MemoryStorage();
  const engage = await FtEngage.init({
    publicKey: 'pk_test_abc',
    endpoint: 'https://api.example.com/',
    platform: options.platform ?? 'web',
    storage,
    flushIntervalMs: null,
    inApp: false,
    requireConsent: options.requireConsent ?? false,
    ...(options.probableMatching === undefined ? {} : { probableMatching: options.probableMatching }),
    now: () => new Date(clock.at),
    fetch: async (url, init) => {
      const path = new URL(url).pathname;
      calls.push({ path, body: JSON.parse(init.body ?? '{}') });
      if (fail.on) throw new Error('offline');
      const answer = answers[path] ?? { status: 200, body: {} };
      return { status: answer.status, text: async () => JSON.stringify(answer.body ?? {}) };
    },
  });
  return { engage, calls, answers, clock, fail, storage };
};

const to = (r: Rig, path: string) => r.calls.filter((c) => c.path === path);
const tick = () => new Promise((resolve) => setTimeout(resolve, 0));

test('a link is reported and delivered to the listener once', async () => {
  const r = await rig();
  r.answers['/v1/attribution/open'] = { status: 200, body: OPENED };
  const got: EngageDeepLink[] = [];
  r.engage.onDeepLink((l) => got.push(l));
  const link = await r.engage.handleLink('https://acme.links.example/summer');
  assert.equal(link?.route, '/cards/gold');
  assert.deepEqual(got.map((l) => [l.route, l.params, l.link, l.deferred]), [['/cards/gold', { id: 'gold' }, 'lnk_1', false]]);
  assert.deepEqual(to(r, '/v1/attribution/open')[0]!.body, { installId: r.engage.id, url: 'https://acme.links.example/summer' });
});

test('a link delivered a moment ago is not delivered again, but a later tap is', async () => {
  const r = await rig();
  r.answers['/v1/attribution/open'] = { status: 200, body: OPENED };
  const got: EngageDeepLink[] = [];
  r.engage.onDeepLink((l) => got.push(l));
  await r.engage.handleLink('https://acme.links.example/summer');
  await r.engage.handleLink(new URL('https://acme.links.example/summer'));
  assert.equal(got.length, 1, 'a replayed launch link navigates once');
  r.clock.at += 6 * 60_000;
  await r.engage.handleLink('https://acme.links.example/summer');
  assert.equal(got.length, 2, 'a later tap is a new open');
});

test('only https links count, and nothing is sent without consent', async () => {
  const r = await rig();
  assert.equal(await r.engage.handleLink('myapp://cards/gold'), null);
  assert.equal(await r.engage.handleLink('http://acme.links.example/x'), null);
  assert.equal(await r.engage.handleLink(`https://acme.links.example/${'a'.repeat(1100)}`), null);
  const denied = await rig({ requireConsent: true });
  assert.equal(await denied.engage.handleLink('https://acme.links.example/x'), null);
  assert.equal(to(r, '/v1/attribution/open').length + to(denied, '/v1/attribution/open').length, 0);
});

test('a link that arrives before the app listens waits, even across a restart', async () => {
  const storage = new MemoryStorage();
  const first = await rig({ storage });
  first.answers['/v1/attribution/open'] = { status: 200, body: OPENED };
  await first.engage.handleLink('https://acme.links.example/summer');
  const restarted = await rig({ storage });
  const got: EngageDeepLink[] = [];
  restarted.engage.onDeepLink((l) => got.push(l));
  await tick();
  assert.equal(got[0]?.route, '/cards/gold', 'kept until someone listens');
  const again = await rig({ storage });
  const more: EngageDeepLink[] = [];
  again.engage.onDeepLink((l) => more.push(l));
  await tick();
  assert.equal(more.length, 0, 'delivered once');
});

test('offline, the link is kept and tried again later, for a day at most', async () => {
  const r = await rig();
  r.answers['/v1/attribution/open'] = { status: 200, body: OPENED };
  const got: EngageDeepLink[] = [];
  r.engage.onDeepLink((l) => got.push(l));
  r.fail.on = true;
  assert.equal(await r.engage.handleLink('https://acme.links.example/a'), null);
  r.fail.on = false;
  await r.engage.retryLinks();
  assert.equal(got[0]?.route, '/cards/gold');
  await r.engage.retryLinks();
  assert.equal(to(r, '/v1/attribution/open').length, 2, 'a delivered link is not sent again');

  r.fail.on = true;
  await r.engage.handleLink('https://acme.links.example/b');
  r.clock.at += 25 * 3_600_000;
  r.fail.on = false;
  await r.engage.retryLinks();
  assert.equal(to(r, '/v1/attribution/open').length, 3, 'a day-old link is dropped');
});

test('a refusal is final and a busy server is retried', async () => {
  const r = await rig();
  r.answers['/v1/attribution/open'] = { status: 404, body: { error: 'not_found' } };
  await r.engage.handleLink('https://acme.links.example/x');
  await r.engage.retryLinks();
  assert.equal(to(r, '/v1/attribution/open').length, 1);
  r.answers['/v1/attribution/open'] = { status: 503 };
  await r.engage.handleLink('https://acme.links.example/y');
  r.answers['/v1/attribution/open'] = { status: 200, body: OPENED };
  await r.engage.retryLinks();
  assert.equal(to(r, '/v1/attribution/open').length, 3);
});

test('the link that led to the install is delivered once, marked deferred', async () => {
  const storage = new MemoryStorage();
  const r = await rig({ platform: 'android', storage });
  r.answers['/v1/attribution/install'] = { status: 200, body: DEFERRED };
  const got: EngageDeepLink[] = [];
  r.engage.onDeepLink((l) => got.push(l));
  await r.engage.reportInstallSource({ referrer: 'ftclick=abc' });
  assert.deepEqual(got.map((l) => [l.deferred, l.confidence, l.method, l.route]), [[true, 'probable', 'probable', '/cards/gold']]);
  await r.engage.forget();
  assert.equal((await rig({ platform: 'android', storage })).engage.id.length > 0, true);
});

test('a first open on an iPhone asks for a probable match once, with the OS version, and only when allowed', async () => {
  const r = await rig({ platform: 'ios' });
  await r.engage.reportInstallSource({ probable: true, osVersion: '17.2' });
  await r.engage.reportInstallSource({ probable: true, osVersion: '17.2' });
  assert.deepEqual(to(r, '/v1/attribution/install').map((c) => c.body), [{ installId: r.engage.id, probable: true, osVersion: '17.2' }]);

  const off = await rig({ platform: 'ios', probableMatching: false });
  await off.engage.reportInstallSource({ probable: true, osVersion: '17.2' });
  assert.equal(to(off, '/v1/attribution/install').length, 0, 'switched off');

  const token = await rig({ platform: 'ios' });
  await token.engage.reportInstallSource({ appleToken: 'tok', probable: true, osVersion: '17.2' });
  assert.deepEqual(to(token, '/v1/attribution/install')[0]!.body, { installId: token.engage.id, appleToken: 'tok' });
});

test('an answer with only the plain deep link still becomes a link', () => {
  const route = deepLinkFromBody({ deepLink: '/promo', source: 'meta' });
  assert.deepEqual([route?.route, route?.url, route?.source], ['/promo', null, 'meta']);
  const web = deepLinkFromBody({ deepLink: 'https://example.com/a' });
  assert.deepEqual([web?.route, web?.url], [null, 'https://example.com/a']);
  assert.equal(deepLinkFromBody({ deepLink: null, deepLinkValue: null }), null);
  assert.equal(deepLinkFromBody(null), null);
});
