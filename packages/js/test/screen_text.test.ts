import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { parseHTML } from 'linkedom';
import { FtEngage, MemoryStorage, readScreenSettings, screenText } from '../src/index.ts';
import { normaliseContent } from '../src/digest.ts';
import { readPage } from '../src/web.ts';

(globalThis as any).CSS ??= { escape: (s: string) => s };
const fixture = JSON.parse(readFileSync(new URL('../../contracts/fixtures/conformance/screen_text.json', import.meta.url), 'utf8'));

test('conformance: screen text is the same on every platform', () => {
  for (const c of fixture.cases) assert.equal(screenText(c.in), c.out, c.in);
});

test('a lone name and an address never leave a delivery page', () => {
  const doc = parseHTML(`<!doctype html><html><head><title>Delivery</title></head><body>
    <h1>Chinedu</h1><h2>12 Adeola Odeku Street, Victoria Island</h2><h3>Delivery today</h3>
    <label for="n">Note for Folasade</label><input id="n" aria-invalid="true" aria-describedby="e"><span id="e">Emeka cannot receive this</span>
    <button>Pay Ifeanyi</button><button>Continue</button>
    <div role="dialog"><h2>Send to Aisha?</h2></div>
  </body></html>`).document as unknown as Document;
  for (const el of Array.from(doc.querySelectorAll('*'))) Object.assign(el, { getBoundingClientRect: undefined });
  const sent = JSON.stringify(normaliseContent(readPage(doc), true).props);
  for (const secret of ['Chinedu', 'Adeola', 'Odeku', 'Victoria', 'Folasade', 'Emeka', 'Ifeanyi', 'Aisha']) assert.ok(!sent.includes(secret), `${secret} left: ${sent}`);
  assert.ok(sent.includes('Delivery today') && sent.includes('Continue'), sent);
});

test('taps and rage taps say how big the viewport was, and nothing when it is unknown', async () => {
  const sent: any[] = [];
  const storage = new MemoryStorage();
  await storage.set('screen.strict', 'on');
  const engage = await FtEngage.init({
    publicKey: 'pk_test_abc',
    endpoint: 'https://api.example.com',
    platform: 'web',
    storage,
    flushIntervalMs: null,
    inApp: false,
    fetch: async (url, init) => {
      if (new URL(url).pathname === '/v1/events') sent.push(...JSON.parse(init.body!).events);
      return { status: 200 };
    },
  });
  engage.screen('Checkout');
  for (let i = 0; i < 3; i += 1) engage.tap({ x: 0.5, y: 0.5, label: 'Chinedu', vw: 1280, vh: 720 });
  engage.screen('Pay');
  engage.tap({ x: 0.1, y: 0.1, vw: 0, vh: 720 });
  await engage.flush(true);
  const rage = sent.find((e) => e.name === 'ui.rage_tap');
  assert.deepEqual([rage.props.vw, rage.props.vh, rage.props.label], [1280, 720, '•••••••']);
  const last = sent.filter((e) => e.name === 'ui.tap').at(-1);
  assert.ok(!('vw' in last.props) && !('vh' in last.props));
});

test('conformance: the settings reply is read the same everywhere', () => {
  const settings = JSON.parse(readFileSync(new URL('../../contracts/fixtures/conformance/sdk_settings.json', import.meta.url), 'utf8'));
  for (const c of settings.cases) assert.equal(readScreenSettings(c.body), c.out, c.body);
});

const client = async (storage: MemoryStorage, reply: () => { status: number; text?: () => Promise<string> }) => {
  const sent: any[] = [];
  const engage = await FtEngage.init({
    publicKey: 'pk_test_abc',
    endpoint: 'https://api.example.com',
    platform: 'web',
    storage,
    flushIntervalMs: null,
    inApp: false,
    fetch: async (url, init) => {
      if (new URL(url).pathname === '/v1/sdk/settings') return reply();
      if (new URL(url).pathname === '/v1/events') sent.push(...JSON.parse(init.body!).events);
      return { status: 200 };
    },
  });
  engage.screen('Delivery');
  return { engage, sent };
};

const page = { title: 'Chinedu', texts: ['12 Adeola Odeku Street'] };

test('screen contents wait for the setting, and an unreadable setting stays strict', async () => {
  const { engage, sent } = await client(new MemoryStorage(), () => ({ status: 500 }));
  engage.content(page);
  engage.tap({ x: 0.5, y: 0.5, label: 'Chinedu' });
  await engage.flush(true);
  assert.ok(!sent.some((e) => e.name === 'screen.changed'));
  assert.equal(sent.find((e) => e.name === 'ui.tap').props.label, '•••••••');
});

test('with the setting off screen text is as before, and it is kept for the next start', async () => {
  const storage = new MemoryStorage();
  const off = () => ({ status: 200, text: async () => '{"strictMasking":false}' });
  const first = await client(storage, off);
  await first.engage.refreshScreenRules();
  first.engage.content(page);
  await first.engage.flush(true);
  const changed = first.sent.find((e) => e.name === 'screen.changed');
  assert.deepEqual([changed.props.title, changed.props.texts], ['Chinedu', '12 Adeola Odeku Street']);
  assert.equal(await storage.get('screen.strict'), 'off');
  const second = await client(storage, () => ({ status: 500 }));
  second.engage.content(page);
  await second.engage.flush(true);
  assert.ok(second.sent.some((e) => e.name === 'screen.changed'));
});
