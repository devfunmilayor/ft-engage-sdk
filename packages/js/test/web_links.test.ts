import test from 'node:test';
import assert from 'node:assert/strict';
import { FtEngage, MemoryStorage } from '../src/index.ts';
import { autoTrack } from '../src/web.ts';

const page = (href: string) => {
  const url = new URL(href);
  const doc = { addEventListener: () => undefined, removeEventListener: () => undefined, visibilityState: 'visible' };
  return { location: { href, host: url.host }, document: doc, addEventListener: () => undefined, removeEventListener: () => undefined, innerWidth: 1000, innerHeight: 800, history: {} };
};

const run = async (href: string, linkDomains?: string[]) => {
  const opens: string[] = [];
  const engage = await FtEngage.init({
    publicKey: 'pk_test_web',
    endpoint: 'https://api.example.com',
    platform: 'web',
    storage: new MemoryStorage(),
    flushIntervalMs: null,
    inApp: false,
    ...(linkDomains ? { linkDomains } : {}),
    fetch: async (url, init) => {
      if (new URL(url).pathname === '/v1/attribution/open') opens.push(JSON.parse(init.body ?? '{}').url);
      return { status: 200, text: async () => '{}' };
    },
  });
  const w = globalThis as { window?: unknown };
  const before = w.window;
  w.window = page(href);
  try {
    const stop = autoTrack(engage, { screens: false, taps: false, errors: false, content: false, inApp: false });
    await new Promise((resolve) => setTimeout(resolve, 20));
    stop();
  } finally {
    w.window = before;
  }
  return opens;
};

test('a page opened on one of the app\'s link domains is reported automatically', async () => {
  assert.deepEqual(await run('https://go.acme.test/summer?x=1', ['go.acme.test']), ['https://go.acme.test/summer?x=1']);
});

test('any other host is left alone unless the app calls handleLink', async () => {
  assert.deepEqual(await run('https://www.acme.test/summer', ['go.acme.test']), []);
  assert.deepEqual(await run('https://go.acme.test/summer'), []);
});
