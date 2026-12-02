import test from 'node:test';
import assert from 'node:assert/strict';
import { createInboxStore } from '../src/index.ts';
import type { Inbox } from '../src/index.ts';

const message = (id: string, read = false) => ({ id, title: `Title ${id}`, body: '', imageUrl: null, deepLink: null, createdAt: '2026-12-02T10:00:00Z', read });

test('the inbox store loads, notifies, and updates the list before the server answers', async () => {
  const calls: string[] = [];
  let served: Inbox | null = { unread: 2, messages: [message('a'), message('b'), message('c', true)] };
  const store = createInboxStore({
    inbox: async () => served,
    markInboxRead: async (ids) => (calls.push(`read ${ids}`), true),
    removeFromInbox: async (ids) => (calls.push(`remove ${ids}`), true),
  });
  const seen: Array<[number, boolean]> = [];
  const stop = store.subscribe(() => seen.push([store.getSnapshot().unread, store.getSnapshot().loading]));
  const before = store.getSnapshot();
  await store.refresh();
  assert.notEqual(store.getSnapshot(), before, 'a change gives a new snapshot');
  assert.deepEqual(seen, [[0, true], [2, false]]);
  await store.markRead(store.getSnapshot().messages[0]!);
  await store.markRead(store.getSnapshot().messages[0]!);
  await store.remove(store.getSnapshot().messages[1]!);
  assert.deepEqual([store.getSnapshot().unread, store.getSnapshot().messages.map((m) => m.id)], [0, ['a', 'c']]);
  assert.deepEqual(calls, ['read a', 'remove b']);
  stop();
  served = null;
  await store.refresh();
  assert.equal(seen.length, 4, 'no calls after unsubscribing');
  assert.deepEqual(store.getSnapshot().messages.map((m) => m.id), ['a', 'c'], 'a failed refresh keeps what was there');
});
