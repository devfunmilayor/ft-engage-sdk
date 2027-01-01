import test from 'node:test';
import assert from 'node:assert/strict';
import { parseHTML } from 'linkedom';
import { secureZone } from '../src/secure_zone.ts';
import { FtEngage, MemoryStorage } from '../src/index.ts';

const view = { innerWidth: 400, innerHeight: 800 };
const pad = '1234567890'.split('').map((d) => `<button>${d}</button>`).join('');
const find = (html: string, selector: string) => parseHTML(`<html><body>${html}</body></html>`).document.querySelector(selector)!;

test('keys and secure fields give an area, and the rest of a login page keeps its positions', () => {
  assert.ok(secureZone(find(`<div id="pad">${pad}</div>`, 'button'), '1', view));
  assert.ok(secureZone(find('<input type="password">', 'input'), null, view));
  assert.equal(secureZone(find('<input type="password"><h1>Enter password</h1><button>Continue</button>', 'button'), 'Continue', view), null);
  assert.equal(secureZone(find('<input type="password"><p>x</p>', 'p'), null, view), null);
  assert.ok(secureZone(find('<h1>Enter your PIN</h1><div id="k">a</div>', '#k'), null, view));
  assert.equal(secureZone(find('<h1>Enter your PIN</h1><button>Back</button>', 'button'), 'Back', view), null);
});

test('a PIN pad sends the area when entry starts and ends, and no tap', async () => {
  const sent: any[] = [];
  const engage = await FtEngage.init({
    publicKey: 'pk_test_abc',
    endpoint: 'https://api.example.com',
    platform: 'web',
    storage: new MemoryStorage(),
    flushIntervalMs: null,
    inApp: false,
    timezone: 'Africa/Lagos',
    frames: { minGapMs: 0 },
    fetch: async (url, init) => (sent.push({ path: new URL(url).pathname, body: JSON.parse(init.body ?? '{}') }), { status: 200 }),
  });
  engage.screen('/pin');
  for (let i = 0; i < 4; i++) engage.zoneTap([0, 300, 400, 300]);
  engage.screen('/home');
  await engage.flush(true);
  const events = sent.filter((s) => s.path === '/v1/replay').flatMap((s) => s.body.events);
  assert.deepEqual(events.map((e) => e.k), ['screen', 'zonetap', 'zonetap', 'screen']);
  assert.equal(JSON.stringify(sent).includes('ui.tap'), false);
});

test('the third quick tap in one place is marked as rage in replay, once, and taps apart are not', async () => {
  const sent: any[] = [];
  const engage = await FtEngage.init({
    publicKey: 'pk_test_abc',
    endpoint: 'https://api.example.com',
    platform: 'web',
    storage: new MemoryStorage(),
    flushIntervalMs: null,
    inApp: false,
    timezone: 'Africa/Lagos',
    frames: { minGapMs: 0 },
    fetch: async (url, init) => (sent.push({ path: new URL(url).pathname, body: JSON.parse(init.body ?? '{}') }), { status: 200 }),
  });
  const press = (x: number, y: number) => {
    engage.touched({ k: 'tap', x, y });
    engage.tap({ x: x / 400, y: y / 800, vw: 400, vh: 800 });
  };
  engage.screen('/pay');
  press(100, 100);
  press(100, 200);
  press(100, 300);
  press(200, 600);
  press(230, 600);
  press(200, 630);
  press(200, 600);
  await engage.flush(true);
  const taps = sent.filter((s) => s.path === '/v1/replay').flatMap((s) => s.body.events).filter((e) => e.k === 'tap');
  assert.deepEqual(taps.map((e) => e.rage === true), [false, false, false, false, false, true, false]);
  const rage = sent.flatMap((s) => s.body.events ?? []).filter((e) => e.name === 'ui.rage_tap');
  assert.deepEqual(rage.map((e) => e.props.taps), [3]);
});
