import test from 'node:test';
import assert from 'node:assert/strict';
import { FtEngage, MemoryStorage, SDK_VERSION, readLink, redactText } from '../src/index.ts';

const rig = async (extra: Partial<Parameters<typeof FtEngage.init>[0]> = {}) => {
  const calls: Array<{ path: string; headers: Record<string, string>; body: any }> = [];
  let status = 200;
  let clock = new Date('2026-11-30T10:00:00Z');
  const storage = new MemoryStorage();
  await storage.set('screen.strict', 'off');
  const engage = await FtEngage.init({
    publicKey: 'pk_test_abc',
    endpoint: 'https://api.example.com/',
    platform: 'web',
    appVersion: '2.1.0',
    appId: 'examplewallet-web',
    storage,
    flushIntervalMs: null,
    timezone: 'Africa/Lagos',
    inApp: false,
    now: () => clock,
    fetch: async (url, init) => {
      calls.push({ path: new URL(url).pathname, headers: init.headers, body: JSON.parse(init.body ?? '{}') });
      return { status };
    },
    ...extra,
  });
  const events = () => calls.filter((c) => c.path === '/v1/events').flatMap((c) => c.body.events);
  return {
    engage,
    calls,
    storage,
    events,
    named: (n: string) => events().filter((e: { name: string }) => e.name === n),
    fail: (s: number) => (status = s),
    advance: (ms: number) => (clock = new Date(clock.getTime() + ms)),
  };
};

test('refuses a secret key', async () => {
  await assert.rejects(FtEngage.init({ publicKey: 'sk_live_x', endpoint: 'https://x', platform: 'web' }), /public key/);
});

test('registers first, then identifies, then sends events with the right headers and ids', async () => {
  const r = await rig({ sync: false });
  await r.engage.identify('ada', { email: 'ada@example.com', traits: { plan: 'gold', balance: 5 } });
  r.engage.track('transfer.sent', { method: 'bank', amount: 100, 'Bad Key': 1 });
  await r.engage.flush();
  assert.deepEqual(r.calls.map((c) => c.path), ['/v1/register', '/v1/identify', '/v1/events']);
  assert.equal(r.calls[0]!.headers.authorization, 'Bearer pk_test_abc');
  assert.equal(r.calls[0]!.headers['x-engage-app'], 'examplewallet-web');
  assert.deepEqual(r.calls[0]!.body, { installId: r.engage.id, platform: 'web', sdkVersion: SDK_VERSION, appVersion: '2.1.0', appId: 'examplewallet-web', timezone: 'Africa/Lagos' });
  assert.deepEqual(r.calls[1]!.body.traits, { plan: 'gold' });
  const sent = r.named('transfer.sent')[0];
  assert.deepEqual(sent.props, { method: 'bank' });
  assert.equal(sent.userId, 'ada');
  assert.match(sent.eventId, /^evt_[a-z0-9]{24}$/);
  assert.match(r.engage.id, /^inst_[a-z0-9]{24}$/);
  assert.deepEqual(r.named('session.started').length, 1);
});

test('keeps events on failure with backoff, and drops a batch the server refuses', async () => {
  const r = await rig();
  await r.engage.flush();
  r.engage.track('a.one');
  r.fail(503);
  await r.engage.flush();
  assert.equal(r.engage.pending, 3, "session.started, app.opened and a.one");
  const tries = r.calls.length;
  await r.engage.flush();
  assert.equal(r.calls.length, tries, 'waits for the backoff');
  r.fail(422);
  await r.engage.flush(true);
  assert.equal(r.engage.pending, 0);
  const restored = await FtEngage.init({ publicKey: 'pk_test_abc', endpoint: 'https://x', platform: 'web', storage: r.storage, flushIntervalMs: null, fetch: async () => ({ status: 200 }) });
  assert.equal(restored.id, r.engage.id, 'the install id survives a restart');
});

test('screens, content, visible errors, taps and rage taps', async () => {
  const r = await rig();
  r.engage.screen('/topUpAmount');
  const page = { title: 'Top up', texts: ['Wallet balance ₦12,500.00'], buttons: ['Continue'], fields: [{ label: 'Amount', filled: false, error: 'Enter at least ₦100' }], errors: [{ where: 'field' as const, message: 'Enter at least ₦100', field: 'Amount' }] };
  r.engage.content(page);
  r.engage.content(page);
  for (let i = 0; i < 3; i++) r.engage.tap({ x: 0.5, y: 0.9, label: 'Continue' });
  await r.engage.flush();
  const changed = r.named('screen.changed');
  assert.equal(changed.length, 1);
  assert.equal(changed[0].props.texts, 'Wallet balance ₦•••');
  assert.equal(changed[0].props.fields, 'Amount (empty, error)');
  assert.deepEqual(r.named('ui.error_shown').map((e: { props: { message: string } }) => e.props.message), ['Enter at least ₦•••']);
  assert.equal(r.named('ui.tap').length, 3);
  assert.equal(r.named('ui.rage_tap').length, 1);
  assert.equal(r.named('screen.viewed')[0].screen, '/topUpAmount');
});

test('errors carry app frames, a signature and the trail, once a minute', async () => {
  const r = await rig();
  r.engage.screen('/sendMoney');
  r.engage.tap({ x: 0.1, y: 0.1, label: 'Send' });
  const err = new TypeError('Cannot read 4111111111111111');
  err.stack = 'TypeError: x\n    at submit (https://app.example.com/static/js/send.js:42:7)\n    at node_modules/react-dom/cjs/react-dom.js:1:1';
  r.engage.error(err);
  r.engage.error(err);
  r.advance(61_000);
  r.engage.error(err, { fatal: true });
  await r.engage.flush();
  const sent = r.named('app.error');
  assert.equal(sent.length, 2);
  assert.equal(sent[0].props.message, 'Cannot read ••••••••••••••••');
  assert.equal(sent[0].props.frames, 'submit (send.js:42)');
  assert.equal(sent[0].props.trail, '/sendMoney > tap Send');
  assert.match(sent[0].props.signature, /^[0-9a-f]{8}$/);
  assert.equal(sent[1].props.fatal, true);
});

test('links tell where people came from, including ad click ids', async () => {
  assert.deepEqual(readLink('https://wallet.example.com/promo?utm_source=meta&utm_medium=paid&utm_campaign=dec_bonus&fbclid=AbC123'), {
    host: 'wallet.example.com', source: 'meta', medium: 'paid', campaign: 'dec_bonus', clickIdType: 'meta',
    referrer: 'utm_source=meta&utm_medium=paid&utm_campaign=dec_bonus&fbclid=AbC123',
  });
  assert.equal(readLink('https://x.com/?ttclid=t1')?.source, 'tiktok');
  assert.equal(readLink('https://x.com/?ScCid=s1')?.clickIdType, 'snapchat');
  assert.equal(readLink('https://x.com/plain'), null);
  const r = await rig();
  await r.engage.openedFrom('myapp://open?utm_source=tiktok&ttclid=T9');
  await r.engage.openedFrom('myapp://open?utm_source=tiktok&ttclid=T10');
  await r.engage.flush();
  assert.equal(r.calls.filter((c) => c.path === '/v1/attribution/install').length, 1);
  assert.deepEqual(r.named('link.opened')[0].props, { url_host: 'open', source: 'tiktok', medium: 'paid', campaign: null, click_id_type: 'tiktok' });
});

test('nothing is collected without consent when consent is required, and forget starts over', async () => {
  const r = await rig({ requireConsent: true });
  r.engage.track('a.one');
  await r.engage.flush(true);
  assert.equal(r.calls.length, 0);
  await r.engage.setConsent(true);
  r.engage.track('a.two');
  await r.engage.flush();
  assert.deepEqual(r.events().map((e: { name: string }) => e.name).filter((n: string) => n.startsWith('a.')), ['a.two']);
  const before = r.engage.id;
  await r.engage.forget();
  assert.notEqual(r.engage.id, before);
  assert.equal(r.engage.pending, 0);
});

test('masking matches the platform', () => {
  assert.equal(redactText('Send ₦5,000 to ada@example.com, account 0123456789, step 2'), 'Send ₦••• to •••@•••, account ••••••••••, step 2');
});

test('registers the app id: what the app set, else the site address on the web, never an address that is not a valid id', async () => {
  const g = globalThis as { location?: unknown };
  const before = g.location;
  try {
    g.location = { hostname: 'wallet.example.com' };
    const web = await rig({ sync: false, appId: undefined as never });
    await web.engage.flush();
    assert.equal(web.calls[0]!.body.appId, 'wallet.example.com');
    assert.equal(web.calls[0]!.headers['x-engage-app'], undefined, 'the key restriction still needs an app id set on purpose');
    const set = await rig({ sync: false, appId: 'ng.example.wallet' });
    await set.engage.flush();
    assert.equal(set.calls[0]!.body.appId, 'ng.example.wallet');
    g.location = { hostname: '[::1]' };
    const odd = await rig({ sync: false, appId: undefined as never });
    await odd.engage.flush();
    assert.equal('appId' in odd.calls[0]!.body, false);
    g.location = { hostname: 'wallet.example.com' };
    const phone = await rig({ sync: false, appId: undefined as never, platform: 'ios' });
    await phone.engage.flush();
    assert.equal('appId' in phone.calls[0]!.body, false, 'a phone app names itself');
  } finally {
    g.location = before;
  }
});

test('revenue is sent beside the props in the smallest unit and is checked', async () => {
  const r = await rig({ sync: false });
  r.engage.track('purchase.completed', { plan: 'pro' }, { revenue: { amount: 250000, currency: 'NGN' } });
  assert.throws(() => r.engage.track('x.y', {}, { revenue: { amount: 12.5, currency: 'NGN' } }), RangeError);
  assert.throws(() => r.engage.track('x.y', {}, { revenue: { amount: 100, currency: 'naira' } }), RangeError);
  await r.engage.flush();
  const sent = r.named('purchase.completed')[0];
  assert.deepEqual(sent.revenue, { amount: 250000, currency: 'NGN' });
  assert.deepEqual(sent.props, { plan: 'pro' });
  assert.equal(r.named('x.y').length, 0);
});

test('a declared task is sent as its own event, and an empty name as nothing', async () => {
  const r = await rig();
  r.engage.taskStarted(' renew_licence ');
  r.engage.taskFinished('renew_licence');
  r.engage.taskFailed('  ');
  await r.engage.flush();
  assert.deepEqual(r.named('ft.task').map((e: { props: unknown }) => e.props), [
    { task: 'renew_licence', state: 'started' },
    { task: 'renew_licence', state: 'finished' },
  ]);
});
