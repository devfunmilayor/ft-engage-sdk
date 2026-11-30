import test from 'node:test';
import assert from 'node:assert/strict';
import { bind, currentRoute, trackNavigation } from '../src/bind.ts';

const fakes = () => {
  const store = new Map<string, string>();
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
  assert.ok(names.includes('app.error'));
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
