import test from 'node:test';
import assert from 'node:assert/strict';
import { InAppEngine, MemoryStorage } from '../src/index.ts';
import type { InAppMessage } from '../src/index.ts';

const message = (id: string, more: Record<string, unknown> = {}) => ({ id, trigger: { event: 'app.opened' }, layout: 'modal', title: id, body: 'b', delaySeconds: 0, maxShows: 5, minHoursBetween: 0, ...more });
const tick = () => new Promise((r) => setTimeout(r, 5));

const world = (calm: Record<string, unknown>, messages = [message('a'), message('b')]) => {
  const storage = new MemoryStorage();
  const clock = { at: Date.parse('2026-11-27T09:00:00Z') };
  const feed: { body: string | null } = { body: JSON.stringify({ messages, calm }) };
  const make = async () => {
    const engine = new InAppEngine({ storage, now: () => new Date(clock.at), track: () => undefined, fetch: async () => feed.body });
    await engine.load();
    const seen: InAppMessage[] = [];
    const gone: string[] = [];
    engine.subscribe((m) => seen.push(m));
    engine.onWithdraw((m) => gone.push(m.id));
    const open = async (event = 'app.opened', screen: string | null = null) => {
      const before = seen.length;
      engine.onEvent(event, screen);
      await tick();
      return seen.length > before ? seen.at(-1)! : null;
    };
    const see = async (m: InAppMessage) => {
      await engine.shown(m);
      engine.dismissed(m);
    };
    return { engine, seen, gone, open, see };
  };
  return { make, clock, feed };
};

test('the daily limit holds across messages, restarts and offline', async () => {
  const w = world({ popupDailyCap: 2 });
  const one = await w.make();
  await one.engine.refresh(true);
  await one.see((await one.open())!);
  await one.see((await one.open())!);
  assert.equal(await one.open(), null);
  w.feed.body = null;
  const later = await w.make();
  assert.equal(await later.open(), null);
  w.clock.at += 25 * 3_600_000;
  assert.ok(await later.open());
});

test('what is not a promotion passes the limit and is not counted', async () => {
  const w = world({ popupDailyCap: 1 }, [message('note', { essential: true })]);
  const one = await w.make();
  await one.engine.refresh(true);
  await one.see((await one.open())!);
  assert.ok(await one.open());
});

test('nothing shows on a marked screen, and what is up comes down', async () => {
  const w = world({ sensitiveScreens: ['otp'] }, [message('a'), message('reply', { essential: true, direct: true })]);
  const one = await w.make();
  one.engine.screenChanged('otp');
  await one.engine.refresh(true);
  assert.equal(await one.open('app.opened', 'otp'), null);
  one.engine.offerHelp('x', { title: 't', body: 'b' });
  assert.equal(one.seen.length, 0);
  assert.ok(await one.open('app.opened', 'home'));
  one.engine.screenChanged('otp');
  assert.deepEqual(one.gone, one.seen.map((m) => m.id));
  one.engine.screenChanged('home');
  one.engine.sensitiveScreens = ['pin'];
  assert.equal(await one.open('app.opened', 'pin'), null);
});

test('a failed payment holds promotions offline until one works', async () => {
  const w = world({ paymentHoldHours: 24 }, [message('offer'), message('rescue', { essential: true, trigger: { event: 'payment.failed' } })]);
  const one = await w.make();
  await one.engine.refresh(true);
  w.feed.body = null;
  const rescue = (await one.open('payment.failed'))!;
  assert.equal(rescue.id, 'rescue');
  await one.see(rescue);
  const later = await w.make();
  assert.equal(await later.open(), null);
  later.engine.onEvent('payment.succeeded', null);
  assert.equal((await later.open())?.id, 'offer');
});
