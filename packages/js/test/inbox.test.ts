import test from 'node:test';
import assert from 'node:assert/strict';
import { FtEngage, MemoryStorage, parseInbox, pushLink } from '../src/index.ts';
import { handlePushClicks } from '../src/sw.ts';

const rig = async () => {
  const calls: Array<{ method: string; path: string; query: string; body: any }> = [];
  const engage = await FtEngage.init({
    publicKey: 'pk_test_abc',
    endpoint: 'https://api.example.com',
    platform: 'web',
    storage: new MemoryStorage(),
    flushIntervalMs: null,
    fetch: async (url, init) => {
      const u = new URL(url);
      calls.push({ method: init.method ?? 'GET', path: u.pathname, query: u.search, body: init.body ? JSON.parse(init.body) : null });
      if (u.pathname === '/v1/inbox') {
        return { status: 200, text: async () => JSON.stringify({ unread: 1, messages: [{ id: 'm1', title: 'Your card', body: 'Order it', imageUrl: 'https://cdn.example.com/c.png', deepLink: 'kudi://cards', createdAt: '2026-12-02T10:00:00Z', read: false }, { id: 'm2', title: 'Old', body: '', read: true }, { title: 'no id' }] }) };
      }
      return { status: 200 };
    },
  });
  return { engage, calls };
};

test('the inbox lists messages, and reading or removing one tells the server', async () => {
  const r = await rig();
  const inbox = await r.engage.inbox();
  assert.deepEqual([inbox?.unread, inbox?.messages.map((m) => m.id)], [1, ['m1', 'm2']]);
  assert.deepEqual([inbox?.messages[0]?.deepLink, inbox?.messages[1]?.imageUrl], ['kudi://cards', null]);
  const read = r.calls.find((c) => c.path === '/v1/inbox')!;
  assert.match(read.query, /installId=/);
  assert.equal(await r.engage.markInboxRead(['m1']), true);
  assert.equal(await r.engage.removeFromInbox(['m2']), true);
  assert.equal(await r.engage.markInboxRead([]), false);
  const posts = r.calls.filter((c) => c.path.startsWith('/v1/inbox/'));
  assert.deepEqual(posts.map((c) => [c.path, c.body.ids]), [['/v1/inbox/read', ['m1']], ['/v1/inbox/delete', ['m2']]]);
  assert.deepEqual(parseInbox(null), { unread: 0, messages: [] });
});

test('a card keeps its buttons, category, pin and expiry, and a plain message gains nothing', () => {
  const [card, plain] = parseInbox({ messages: [{ id: 'm1', title: 'Offer', category: 'Offers', pinned: true, expiresAt: '2026-12-04T10:00:00Z', buttons: [{ label: 'Pay', link: '/pay' }, { link: '/nameless' }, { label: 'Later' }] }, { id: 'm2', title: 'Old' }] }).messages;
  assert.deepEqual([card?.buttons, card?.category, card?.pinned, card?.expiresAt], [[{ label: 'Pay', link: '/pay' }, { label: 'Later', link: null }], 'Offers', true, '2026-12-04T10:00:00Z']);
  assert.deepEqual(['buttons', 'category', 'pinned', 'expiresAt'].filter((k) => k in plain!), []);
});

test('a tapped push gives back its deep link, and the service worker opens a web link from it', async () => {
  const r = await rig();
  assert.equal(r.engage.pushOpened({ stepId: 's1', deepLink: 'kudi://cards/new' }), 'kudi://cards/new');
  assert.equal(r.engage.pushOpened({ stepId: 's2' }), null);
  assert.equal(pushLink({ deepLink: 'x'.repeat(501) }), null);
  let listener: ((e: any) => void) | null = null;
  const opened: string[] = [];
  handlePushClicks({ addEventListener: (_t, fn) => (listener = fn), clients: { openWindow: async (u) => opened.push(u) }, location: { origin: 'https://app.example.com' } });
  const waits: Promise<unknown>[] = [];
  listener!({ notification: { data: { stepId: 's3', deepLink: '/cards/new' }, close: () => undefined }, waitUntil: (p: Promise<unknown>) => waits.push(p) });
  listener!({ notification: { data: { stepId: 's4', deepLink: 'https://evil.example.com/x' }, close: () => undefined }, waitUntil: (p: Promise<unknown>) => waits.push(p) });
  await Promise.all(waits);
  assert.deepEqual(opened, ['https://app.example.com/cards/new?ft_push=s3', 'https://app.example.com/?ft_push=s4']);
});
