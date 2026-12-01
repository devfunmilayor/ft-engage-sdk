import test from 'node:test';
import assert from 'node:assert/strict';
import { validateIssue } from '@ft-engage/contracts';
import { FtEngage, MemoryStorage } from '../src/index.ts';

const rig = async (storage = new MemoryStorage(), requireConsent = false) => {
  const calls: Array<{ path: string; body: any }> = [];
  let status = 200;
  const engage = await FtEngage.init({
    publicKey: 'pk_test_abc',
    endpoint: 'https://api.example.com',
    platform: 'web',
    storage,
    flushIntervalMs: null,
    requireConsent,
    timezone: 'Africa/Lagos',
    now: () => new Date('2026-12-01T09:30:00Z'),
    fetch: async (url, init) => {
      calls.push({ path: new URL(url).pathname, body: JSON.parse(init.body ?? '{}') });
      if (status === 0) throw new Error('offline');
      return { status };
    },
  });
  return { engage, calls, issues: () => calls.filter((c) => c.path === '/v1/issues').map((c) => c.body), set: (s: number) => (status = s) };
};

test('a failed sign in is reported at once, masked and matching the contract', async () => {
  const r = await rig();
  const ok = await r.engage.reportIssue('sign_in_failed', {
    code: 'wrong_credentials',
    message: 'No account for ada@example.com',
    screen: '/sign-in',
    httpStatus: 401,
    requestId: 'req_7f3a91',
    attemptedEmail: ' ADA@example.com',
    attemptedPhone: '+234 801 234 5678',
    props: { method: 'email' },
  });
  assert.equal(ok, true);
  const [body] = r.issues();
  assert.deepEqual(validateIssue(body).errors, []);
  assert.match(body.issueId, /^iss_/);
  assert.equal(body.message, 'No account for •••@•••');
  assert.equal(body.attemptedEmail, 'ada@example.com');
  assert.equal(body.attemptedPhone, '+2348012345678');
  assert.equal(body.installId, r.engage.id);
});

test('secrets are refused and malformed contact details are left out', async () => {
  const r = await rig();
  await assert.rejects(r.engage.reportIssue('sign_in_failed', { props: { password: 'x' } }), /secret/);
  await assert.rejects(r.engage.reportIssue('app_error', { code: 'Bad Code' }), /lowercase/);
  await r.engage.reportIssue('sign_in_failed', { attemptedEmail: 'nope', attemptedPhone: '0801' });
  const [body] = r.issues();
  assert.equal('attemptedEmail' in body, false);
  assert.equal('attemptedPhone' in body, false);
});

test('an issue that could not be sent survives a restart and is sent once', async () => {
  const storage = new MemoryStorage();
  const first = await rig(storage);
  first.set(0);
  assert.equal(await first.engage.reportIssue('payment_failed', { code: 'network' }), false);
  const again = await rig(storage);
  await again.engage.flush(true);
  await again.engage.flush(true);
  assert.equal(again.issues().length, 1);
  assert.equal(again.issues()[0].kind, 'payment_failed');
});

test('nothing is reported without consent', async () => {
  const r = await rig(new MemoryStorage(), true);
  assert.equal(await r.engage.reportIssue('app_error'), false);
  assert.equal(r.issues().length, 0);
});
