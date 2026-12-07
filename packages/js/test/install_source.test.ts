import test from 'node:test';
import assert from 'node:assert/strict';
import { FtEngage, MemoryStorage } from '../src/index.ts';

const rig = async (attributionStatus: number, requireConsent = false) => {
  const sent: any[] = [];
  const engage = await FtEngage.init({
    publicKey: 'pk_test_abc',
    endpoint: 'https://api.example.com/',
    platform: 'android',
    storage: new MemoryStorage(),
    flushIntervalMs: null,
    inApp: false,
    requireConsent,
    fetch: async (url, init) => {
      if (new URL(url).pathname !== '/v1/attribution/install') return { status: 200 };
      sent.push(JSON.parse(init.body ?? '{}'));
      return { status: attributionStatus };
    },
  });
  return { engage, sent };
};

test('the Play referrer is sent once with the install id', async () => {
  const { engage, sent } = await rig(200);
  await engage.reportInstallSource({ referrer: 'utm_source=ftengage&ftc=abc' });
  await engage.reportInstallSource({ referrer: 'utm_source=ftengage&ftc=abc' });
  assert.equal(sent.length, 1);
  assert.deepEqual(sent[0], { installId: engage.id, referrer: 'utm_source=ftengage&ftc=abc' });
});

test('an Apple token the server cannot match yet is tried three times at most', async () => {
  const { engage, sent } = await rig(404);
  for (let i = 0; i < 5; i++) await engage.reportInstallSource({ appleToken: 'tok' });
  assert.equal(sent.length, 3);
  assert.equal(sent[0].appleToken, 'tok');
});

test('nothing is sent without consent or without a source, and forget starts over', async () => {
  const blocked = await rig(200, true);
  await blocked.engage.reportInstallSource({ referrer: 'r=1' });
  assert.equal(blocked.sent.length, 0);
  const { engage, sent } = await rig(200);
  await engage.reportInstallSource({});
  await engage.reportInstallSource({ referrer: 'r=1' });
  assert.equal(sent.length, 0);
  await engage.forget();
  await engage.reportInstallSource({ referrer: 'r=1' });
  assert.equal(sent.length, 1);
});
