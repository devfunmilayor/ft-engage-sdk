import test from 'node:test';
import assert from 'node:assert/strict';
import { bind, currentRoute, parseOsVersion, trackNavigation } from '../src/bind.ts';
import { watchDeepLinks } from '../src/deep_link.ts';

const fakes = () => {
  const store = new Map<string, string>([['ft_engage.screen.strict', 'off']]);
  const listeners: Record<string, (v: any) => void> = {};
  let handler: (e: unknown, f?: boolean) => void = () => undefined;
  const seen: unknown[] = [];
  const sent: Array<{ path: string; body: any }> = [];
  return {
    sent,
    seen,
    listeners,
    deps: {
      os: 'android',
      appState: { addEventListener: (_: 'change', fn: (s: string) => void) => ((listeners.app = fn), { remove: () => delete listeners.app }) },
      linking: {
        getInitialURL: async () => 'examplewallet://home?utm_source=snapchat&ScCid=S1',
        addEventListener: (_: 'url', fn: (e: { url: string }) => void) => ((listeners.url = fn), { remove: () => delete listeners.url }),
      },
      errorUtils: {
        getGlobalHandler: () => (e: unknown) => seen.push(e),
        setGlobalHandler: (fn: (e: unknown, f?: boolean) => void) => (handler = fn),
      },
      asyncStorage: {
        getItem: async (k: string) => store.get(k) ?? null,
        setItem: async (k: string, v: string) => void store.set(k, v),
        removeItem: async (k: string) => void store.delete(k),
      },
    },
    crash: (e: unknown, fatal: boolean) => handler(e, fatal),
    store,
    fetch: async (url: string, init: { body?: string }) => {
      sent.push({ path: new URL(url).pathname, body: JSON.parse(init.body ?? '{}') });
      return { status: 200 };
    },
  };
};

test('binds storage, deep links, crashes and background flushes, and keeps the previous crash handler', async () => {
  const f = fakes();
  const { engage, stop } = await bind({ publicKey: 'pk_test_rn', endpoint: 'https://api.example.com', flushIntervalMs: null, fetch: f.fetch }, f.deps);
  assert.ok([...f.store.keys()].includes('ft_engage.install'));
  engage.screen('TopUp');
  f.crash(new Error('boom'), true);
  assert.equal(f.seen.length, 1, 'the app keeps its own crash handler');
  f.listeners.app!('background');
  await engage.flush(true);
  const events = f.sent.filter((s) => s.path === '/v1/events').flatMap((s) => s.body.events);
  const names = events.map((e: { name: string }) => e.name);
  assert.ok(names.includes('link.opened'));
  assert.ok(names.includes('app.error'), JSON.stringify(f.sent.map((s) => s.path + ' ' + (s.body.events ?? []).map((e: any) => e.name).join(','))));
  assert.equal(events.find((e: { name: string }) => e.name === 'app.error').props.source, 'react-native');
  assert.equal(f.sent.find((s) => s.path === '/v1/register')!.body.platform, 'android');
  assert.equal(f.sent.filter((s) => s.path === '/v1/attribution/install').length, 1);
  stop();
  assert.equal(f.listeners.app, undefined);
});

test('the current React Navigation route is the deepest focused one', async () => {
  const state = { index: 1, routes: [{ name: 'Home' }, { name: 'Wallet', state: { index: 0, routes: [{ name: 'TopUpAmount' }] } }] };
  assert.equal(currentRoute(state), 'TopUpAmount');
  assert.equal(currentRoute(undefined), null);
  const f = fakes();
  const { engage } = await bind({ publicKey: 'pk_test_rn', endpoint: 'https://x', flushIntervalMs: null, fetch: f.fetch, links: false }, f.deps);
  trackNavigation(engage, state);
  await engage.flush(true);
  const views = f.sent.filter((s) => s.path === '/v1/events').flatMap((s) => s.body.events).filter((e: { name: string }) => e.name === 'screen.viewed');
  assert.equal(views[0].screen, 'TopUpAmount');
});

test('a React Native app reports an issue through the same engine, stored in AsyncStorage while offline', async () => {
  const f = fakes();
  const { engage, stop } = await bind({ publicKey: 'pk_test_rn', endpoint: 'https://api.example.com', flushIntervalMs: null, fetch: f.fetch }, f.deps);
  const ok = await engage.reportIssue('sign_in_failed', { code: 'wrong_credentials', screen: 'SignIn', attemptedEmail: 'ada@example.com' });
  assert.equal(ok, true);
  const issue = f.sent.find((s) => s.path === '/v1/issues')!.body;
  assert.deepEqual([issue.kind, issue.code, issue.screen, issue.attemptedEmail], ['sign_in_failed', 'wrong_credentials', 'SignIn', 'ada@example.com']);
  assert.equal(f.store.get('ft_engage.issues'), '[]');
  stop();
});

test('an error alert on a sign-in screen is reported as an error the person saw, and the alert still shows', async () => {
  const f = fakes();
  const shown: unknown[][] = [];
  const alert = { alert: (...args: unknown[]) => void shown.push(args) };
  const { engage, stop } = await bind({ publicKey: 'pk_test_rn', endpoint: 'https://api.example.com', flushIntervalMs: null, inApp: false, fetch: f.fetch }, { ...f.deps, alert });
  engage.screen('SignIn');
  alert.alert('Sign in failed', 'Incorrect email or password', [{ text: 'OK' }]);
  alert.alert('Saved', 'Your details were updated');
  await engage.flush(true);
  const events = f.sent.filter((s) => s.path === '/v1/events').flatMap((s) => s.body.events);
  const errors = events.filter((e: any) => e.name === 'ui.error_shown');
  assert.equal(errors.length, 1);
  assert.deepEqual([errors[0].props.where, errors[0].props.message, errors[0].screen], ['dialog', 'Sign in failed: Incorrect email or password', 'SignIn']);
  assert.equal(shown.length, 2, 'the app still shows its alerts');
  stop();
  alert.alert('After', 'stop');
  assert.equal(shown.length, 3);
});

test('React Native takes masked frames through the native module: on a new screen, and at once on an error alert', async () => {
  const f = fakes();
  let shots = 0;
  const capture = async (level: string) => {
    shots += 1;
    assert.equal(level, 'sensitive');
    return { data: 'AAAA', mime: 'image/jpeg' as const, width: 360, height: 780, hash: shots === 1 ? '00000000ffffffff' : 'ffffffff00000000', kind: 'image' as const };
  };
  const alert = { alert: (..._: unknown[]) => undefined };
  const { engage, stop } = await bind(
    { publicKey: 'pk_test_rn', endpoint: 'https://api.example.com', flushIntervalMs: null, inApp: false, fetch: f.fetch, frames: { minGapMs: 0, everythingOnMobileData: false }, unmetered: () => false },
    { ...f.deps, alert, capture },
  );
  trackNavigation(engage, { routes: [{ name: 'SignIn' }] });
  await new Promise((r) => setTimeout(r, 420));
  assert.equal(f.sent.filter((s) => s.path === '/v1/replay/frames').length, 0, 'a screen frame waits for Wi-Fi');
  alert.alert('Sign in failed', 'Incorrect email or password');
  await new Promise((r) => setTimeout(r, 200));
  assert.equal(f.sent.filter((s) => s.path === '/v1/replay/frames').length, 2, 'the error frame and the clean frame before it');
  const chunk = f.sent.find((s) => s.path === '/v1/replay')!.body;
  assert.deepEqual(chunk.events.map((e: any) => e.k), ['screen', 'frame', 'frame']);
  assert.equal(chunk.events[2].err, 'Sign in failed: Incorrect email or password');
  stop();
});

test('integrity uses the native checks and attestation, and marks an App Attest key verified', async () => {
  const f = fakes();
  const calls: string[] = [];
  const reports: any[] = [];
  const deps = {
    ...f.deps,
    os: 'ios',
    integrity: {
      checks: async (id: string | null) => (calls.push(`checks:${id}`), ['jailbreak']),
      token: async (nonce: string) => (calls.push(`token:${nonce.length}`), { kind: 'app_attest' as const, keyId: 'a2V5LWlkLWZvci10ZXN0cy0xMjM=', attestation: 'b2JqZWN0LWZvci10ZXN0cw==' }),
      verified: async () => void calls.push('verified'),
    },
  };
  const fetch = async (url: string, init: { body?: string }) => {
    const path = new URL(url).pathname;
    if (path === '/v1/integrity/challenge') return { status: 200, text: async () => JSON.stringify({ nonce: 'N'.repeat(43) }) };
    if (path === '/v1/integrity') {
      reports.push(JSON.parse(init.body!));
      return { status: 200, text: async () => JSON.stringify({ risk: 35, verified: true }) };
    }
    return { status: 200 };
  };
  const { stop } = await bind({ publicKey: 'pk_test_rn', endpoint: 'https://api.example.com', flushIntervalMs: null, fetch, integrity: true, appIdentity: 'io.example.wallet' }, deps);
  for (let i = 0; i < 50 && !calls.includes('verified'); i++) await new Promise((r) => setTimeout(r, 5));
  assert.deepEqual(calls, ['checks:io.example.wallet', 'token:43', 'verified']);
  assert.deepEqual(reports[0].checks, ['jailbreak']);
  assert.equal(reports[0].platform, 'ios');
  assert.equal(reports[0].token.kind, 'app_attest');
  stop();
});

test('reads the install source from the native module once, without app code', async () => {
  const f = fakes();
  let reads = 0;
  const deps = { ...f.deps, installSource: async () => ((reads += 1), { referrer: 'utm_source=ftengage&ftc=abc' }) };
  const first = await bind({ publicKey: 'pk_test_rn', endpoint: 'https://api.example.com', flushIntervalMs: null, inApp: false, links: false, fetch: f.fetch }, deps);
  await new Promise((r) => setTimeout(r, 20));
  first.stop();
  const again = await bind({ publicKey: 'pk_test_rn', endpoint: 'https://api.example.com', flushIntervalMs: null, inApp: false, links: false, fetch: f.fetch }, deps);
  await new Promise((r) => setTimeout(r, 20));
  again.stop();
  const sent = f.sent.filter((s) => s.path === '/v1/attribution/install');
  assert.equal(reads, 2);
  assert.equal(sent.length, 1);
  assert.equal(sent[0]!.body.referrer, 'utm_source=ftengage&ftc=abc');
  const off = fakes();
  await bind({ publicKey: 'pk_test_rn', endpoint: 'https://x', flushIntervalMs: null, inApp: false, links: false, installSource: false, fetch: off.fetch }, { ...off.deps, installSource: async () => ({ referrer: 'r=1' }) });
  await new Promise((r) => setTimeout(r, 20));
  assert.equal(off.sent.filter((s) => s.path === '/v1/attribution/install').length, 0);
});

test('registers the package name or bundle id the native module reads, unless the app set its own', async () => {
  const f = fakes();
  const base = { publicKey: 'pk_test_rn', endpoint: 'https://api.example.com', flushIntervalMs: null, inApp: false, links: false, sync: false, fetch: f.fetch };
  const read = await bind(base, { ...f.deps, appId: async () => 'ng.example.wallet' });
  await read.engage.flush();
  read.stop();
  assert.equal(f.sent.find((s) => s.path === '/v1/register')!.body.appId, 'ng.example.wallet');
  const g = fakes();
  const own = await bind({ ...base, fetch: g.fetch, appId: 'own-name' }, { ...g.deps, appId: async () => 'ng.example.wallet' });
  await own.engage.flush();
  own.stop();
  assert.equal(g.sent.find((s) => s.path === '/v1/register')!.body.appId, 'own-name');
});

const deepLinkBody = { ok: true, deepLinkValue: { route: '/cards/gold', params: { id: 'gold' }, link: 'lnk_1', deferred: false, method: 'click_id' } };

const linkRig = (os: string) => {
  const f = fakes();
  const calls: Array<{ path: string; body: any }> = [];
  const fetch = async (url: string, init: { body?: string }) => {
    const path = new URL(url).pathname;
    calls.push({ path, body: JSON.parse(init.body ?? '{}') });
    return { status: 200, text: async () => JSON.stringify(path === '/v1/attribution/open' ? deepLinkBody : {}) };
  };
  return { f, calls, fetch, deps: { ...f.deps, os } };
};

test('autoLinks reports an https link from a cold start and from a later tap, and hands it to onDeepLink once', async () => {
  const r = linkRig('android');
  r.deps.linking.getInitialURL = async () => 'https://acme.links.example/summer';
  const { engage, stop } = await bind({ publicKey: 'pk_test_rn', endpoint: 'https://api.example.com', flushIntervalMs: null, inApp: false, autoLinks: true, fetch: r.fetch }, r.deps);
  const got: any[] = [];
  engage.onDeepLink((l) => got.push(l));
  await new Promise((resolve) => setTimeout(resolve, 20));
  assert.deepEqual(got.map((l) => [l.route, l.params, l.deferred]), [['/cards/gold', { id: 'gold' }, false]]);
  r.f.listeners.url!({ url: 'myapp://cards/gold' });
  r.f.listeners.url!({ url: 'https://acme.links.example/other' });
  await new Promise((resolve) => setTimeout(resolve, 20));
  const opens = r.calls.filter((c) => c.path === '/v1/attribution/open');
  assert.deepEqual(opens.map((c) => c.body.url), ['https://acme.links.example/summer', 'https://acme.links.example/other'], 'only https links are reported');
  assert.equal(got.length, 2);
  stop();
});

test('without autoLinks nothing is reported until the app calls handleLink', async () => {
  const r = linkRig('android');
  r.deps.linking.getInitialURL = async () => 'https://acme.links.example/summer';
  const { engage } = await bind({ publicKey: 'pk_test_rn', endpoint: 'https://api.example.com', flushIntervalMs: null, inApp: false, fetch: r.fetch }, r.deps);
  await new Promise((resolve) => setTimeout(resolve, 20));
  assert.equal(r.calls.filter((c) => c.path === '/v1/attribution/open').length, 0);
  const link = await engage.handleLink('https://acme.links.example/summer');
  assert.equal(link?.route, '/cards/gold');
});

test('an iPhone first open with no other signal asks for a probable match with the OS version, once, unless switched off', async () => {
  const r = linkRig('ios');
  const deps = { ...r.deps, osVersion: '17.2.1' };
  const first = await bind({ publicKey: 'pk_test_rn', endpoint: 'https://api.example.com', flushIntervalMs: null, inApp: false, links: false, fetch: r.fetch }, deps);
  await new Promise((resolve) => setTimeout(resolve, 20));
  first.stop();
  const again = await bind({ publicKey: 'pk_test_rn', endpoint: 'https://api.example.com', flushIntervalMs: null, inApp: false, links: false, fetch: r.fetch }, deps);
  await new Promise((resolve) => setTimeout(resolve, 20));
  again.stop();
  const sent = r.calls.filter((c) => c.path === '/v1/attribution/install');
  assert.equal(sent.length, 1);
  assert.deepEqual(sent[0]!.body, { installId: first.engage.id, probable: true, osVersion: '17.2' });

  const off = linkRig('ios');
  await bind({ publicKey: 'pk_test_rn', endpoint: 'https://x', flushIntervalMs: null, inApp: false, links: false, probableMatching: false, fetch: off.fetch }, { ...off.deps, osVersion: '17.2' });
  await new Promise((resolve) => setTimeout(resolve, 20));
  assert.equal(off.calls.filter((c) => c.path === '/v1/attribution/install').length, 0);

  const android = linkRig('android');
  await bind({ publicKey: 'pk_test_rn', endpoint: 'https://x', flushIntervalMs: null, inApp: false, links: false, fetch: android.fetch }, { ...android.deps, osVersion: '14' });
  await new Promise((resolve) => setTimeout(resolve, 20));
  assert.equal(android.calls.filter((c) => c.path === '/v1/attribution/install').length, 0, 'Android sends only the Play referrer');
});

test('the OS version is the major and minor number', () => {
  assert.equal(parseOsVersion('17.2.1'), '17.2');
  assert.equal(parseOsVersion('18'), '18');
  assert.equal(parseOsVersion(16.4), '16.4');
  assert.equal(parseOsVersion(undefined), null);
  assert.equal(parseOsVersion('beta'), null);
});

test('useDeepLink listens through watchDeepLinks and stops when told', async () => {
  const r = linkRig('android');
  const { engage } = await bind({ publicKey: 'pk_test_rn', endpoint: 'https://api.example.com', flushIntervalMs: null, inApp: false, links: false, fetch: r.fetch }, r.deps);
  await engage.handleLink('https://acme.links.example/summer');
  const got: any[] = [];
  const stop = watchDeepLinks(engage, (l) => got.push(l));
  await new Promise((resolve) => setTimeout(resolve, 5));
  assert.equal(got.length, 1, 'a link that arrived first is handed over');
  stop();
  r.calls.length = 0;
  await engage.handleLink('https://acme.links.example/other');
  assert.equal(got.length, 1);
});
