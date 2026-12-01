import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { FtEngage, MemoryStorage, bandOf, browserChecks, riskOf } from '../src/index.ts';

const conformance = JSON.parse(readFileSync(new URL('../../contracts/fixtures/conformance/integrity.json', import.meta.url), 'utf8'));

test('risk and bands match the shared cases', () => {
  for (const c of conformance.cases) {
    assert.equal(riskOf(c.checks), c.risk, c.checks.join());
    assert.equal(bandOf(c.risk), c.band);
  }
});

test('a browser driven by a script is seen, a normal one is not', () => {
  assert.deepEqual(browserChecks({ navigator: { webdriver: false, userAgent: 'Mozilla/5.0 Chrome/140', languages: ['en-NG'] }, document: {} }), []);
  assert.deepEqual(browserChecks({ navigator: { webdriver: true, userAgent: 'Mozilla/5.0 HeadlessChrome/140', languages: [] }, document: {} }), ['automation', 'headless']);
  assert.deepEqual(browserChecks({ navigator: { userAgent: 'Mozilla/5.0' }, document: { $cdc_asdjflasutopfhvcZLmcfl_: 1 } }), ['automation']);
  assert.deepEqual(browserChecks({ navigator: {}, document: {}, __playwright: {} }), ['automation']);
});

const rig = (serverRisk: number) => {
  const calls: Array<{ path: string; body: any }> = [];
  let clock = new Date('2026-12-01T10:00:00Z');
  const storage = new MemoryStorage();
  const init = (extra: object) =>
    FtEngage.init({
      publicKey: 'pk_test_abc', endpoint: 'https://api.example.com', platform: 'android', storage, flushIntervalMs: null, inApp: false, now: () => clock,
      fetch: async (url, req) => {
        const path = new URL(url).pathname;
        calls.push({ path, body: req.body ? JSON.parse(req.body) : null });
        if (path === '/v1/integrity/challenge') return { status: 200, text: async () => JSON.stringify({ nonce: 'N'.repeat(43) }) };
        if (path === '/v1/integrity') return { status: 200, text: async () => JSON.stringify({ risk: serverRisk, verified: true }) };
        return { status: 200 };
      },
      ...extra,
    });
  return { calls, init, advance: (ms: number) => (clock = new Date(clock.getTime() + ms)) };
};

test('reports checks with the attestation, once a day, and an event only when the band changes', async () => {
  const r = rig(60);
  const engage = await r.init({ integrity: { checks: () => ['root', 'debugger'], token: async (nonce: string) => ({ kind: 'play_integrity', value: `token-for-${nonce}` }) } });
  const first = await engage.checkIntegrity();
  assert.deepEqual(first, { risk: 60, band: 'high', checks: ['root', 'debugger'], verified: true });
  const report = r.calls.find((c) => c.path === '/v1/integrity')!.body;
  assert.deepEqual({ ...report, sdkVersion: undefined }, { installId: engage.id, platform: 'android', nonce: 'N'.repeat(43), checks: ['root', 'debugger'], risk: 60, sdkVersion: undefined, token: { kind: 'play_integrity', value: `token-for-${'N'.repeat(43)}` } });
  assert.equal(await engage.checkIntegrity(), null, 'once a day');
  r.advance(86_400_001);
  await engage.checkIntegrity();
  await engage.flush(true);
  const events = r.calls.filter((c) => c.path === '/v1/events').flatMap((c) => c.body.events).filter((e: any) => e.name === 'app.integrity');
  assert.equal(events.length, 1, 'the band did not change the second time');
  assert.deepEqual(events[0].props, { risk: 60, band: 'high', checks: 'root,debugger', verified: true });
});

test('nothing is checked or sent without consent', async () => {
  const r = rig(0);
  const engage = await r.init({ requireConsent: true, integrity: true });
  assert.equal(await engage.checkIntegrity(true), null);
  assert.equal(r.calls.length, 0);
});
