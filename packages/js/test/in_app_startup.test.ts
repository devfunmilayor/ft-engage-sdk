import test from 'node:test';
import assert from 'node:assert/strict';
import { InAppEngine, MemoryStorage } from '../src/index.ts';

const message = (id: string, extra: Record<string, unknown> = {}) => ({
  id, trigger: { event: 'app.opened' }, layout: 'modal', title: 'Hi', body: 'Welcome back.', delaySeconds: 0, maxShows: 1, minHoursBetween: 24, updatedAt: '2026-12-27T10:00:00.000Z', ...extra,
});
const settle = () => new Promise((r) => setTimeout(r, 5));

const world = () => {
  const w = { now: Date.parse('2026-12-27T14:30:00Z'), feed: [message('m1')] as unknown[] | null, fetches: 0, seen: [] as string[] };
  const engine = new InAppEngine({
    storage: new MemoryStorage(),
    now: () => new Date(w.now),
    track: () => undefined,
    fetch: async () => {
      w.fetches += 1;
      return w.feed && JSON.stringify({ messages: w.feed });
    },
  });
  return { ...w, w, engine, draw: () => engine.subscribe((m) => w.seen.push(m.id)) };
};

test('a message due before the app draws is kept until it does', async () => {
  const { w, engine, draw } = world();
  await engine.refresh();
  engine.onEvent('app.opened', null);
  await settle();
  draw();
  await settle();
  assert.deepEqual(w.seen, ['m1']);
});

test('a kept message that was paused meanwhile is dropped', async () => {
  const { w, engine, draw } = world();
  await engine.refresh();
  engine.onEvent('app.opened', null);
  await settle();
  w.feed = [];
  await engine.refresh(true);
  draw();
  await settle();
  assert.deepEqual(w.seen, []);
});

test('a message fetched just after the app opened shows in that run, and only once', async () => {
  const { w, engine, draw } = world();
  w.feed = [message('m1', { maxShows: 5, minHoursBetween: 0 })];
  draw();
  engine.onEvent('app.opened', null);
  await engine.refresh();
  await settle();
  assert.deepEqual(w.seen, ['m1']);
  const m = engine.messages[0]!;
  await engine.shown(m);
  engine.dismissed(m);
  await engine.refresh(true);
  await settle();
  assert.deepEqual(w.seen, ['m1']);
});

test('an event from a while ago is not answered', async () => {
  const { w, engine, draw } = world();
  draw();
  engine.onEvent('app.opened', null);
  w.now += 31_000;
  await engine.refresh();
  await settle();
  assert.deepEqual(w.seen, []);
});

test('a failed fetch is tried again at the next chance, a good one is not repeated', async () => {
  const { w, engine } = world();
  w.feed = null;
  await engine.refresh();
  w.feed = [message('m1')];
  await engine.refresh();
  await engine.refresh();
  assert.equal(w.fetches, 2);
  assert.equal(engine.messages.length, 1);
});
