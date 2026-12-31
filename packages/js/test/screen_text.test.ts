import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { parseHTML } from 'linkedom';
import { FtEngage, MemoryStorage, screenText } from '../src/index.ts';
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
  const sent = JSON.stringify(normaliseContent(readPage(doc)).props);
  for (const secret of ['Chinedu', 'Adeola', 'Odeku', 'Victoria', 'Folasade', 'Emeka', 'Ifeanyi', 'Aisha']) assert.ok(!sent.includes(secret), `${secret} left: ${sent}`);
  assert.ok(sent.includes('Delivery today') && sent.includes('Continue'), sent);
});

test('taps and rage taps say how big the viewport was, and nothing when it is unknown', async () => {
  const sent: any[] = [];
  const engage = await FtEngage.init({
    publicKey: 'pk_test_abc',
    endpoint: 'https://api.example.com',
    platform: 'web',
    storage: new MemoryStorage(),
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
