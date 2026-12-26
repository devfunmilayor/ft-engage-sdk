// How saved messages (no `adapt: 1`) are drawn, recorded on the 0.37.0 renderer before adaptive drawing was added.
// Record again only for a deliberate change: RECORD_LEGACY=1 node --test test/legacy_look.test.ts
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, writeFileSync } from 'node:fs';
import { parseHTML } from 'linkedom';
import { FtEngage, MemoryStorage } from '../src/index.ts';
import { mountInApp } from '../src/web.ts';
import { cases } from './support/legacy_designs.ts';

const file = new URL('./fixtures/legacy_look.json', import.meta.url);
const tick = () => new Promise((r) => setTimeout(r, 5));

const draw = async (msg: Record<string, unknown>, style?: Record<string, unknown>) => {
  const { document } = parseHTML('<!doctype html><html><head></head><body></body></html>');
  const feed = JSON.stringify({ messages: [msg] });
  const engage = await FtEngage.init({
    publicKey: 'pk_test_legacy',
    endpoint: 'https://api.example.com',
    platform: 'web',
    storage: new MemoryStorage(),
    flushIntervalMs: null,
    timezone: 'Africa/Lagos',
    shareDesign: false,
    fetch: async () => ({ status: 200, text: async () => feed }),
  });
  await engage.inApp!.refresh(true);
  const stop = mountInApp(engage, { document: document as unknown as Document, ...(style ? { style } : {}) });
  await tick();
  engage.track('promo.seen');
  await tick();
  const host = (document.body as any).firstElementChild;
  const out = host?.shadowRoot?.innerHTML ?? null;
  stop();
  engage.close();
  return out as string | null;
};

const styled = { accent: '#AA0000', background: '#FAFAFA', text: '#111111', radius: 4, font: 'Inter' };

test('saved messages are drawn exactly as before', async () => {
  const drawn: Record<string, string | null> = {};
  for (const [name, msg] of cases) {
    drawn[name] = await draw(msg);
    drawn[`${name}+style`] = await draw(msg, styled);
  }
  if (process.env.RECORD_LEGACY) writeFileSync(file, `${JSON.stringify(drawn, null, 1)}\n`);
  const saved = JSON.parse(readFileSync(file, 'utf8')) as Record<string, string>;
  assert.equal(Object.keys(saved).length, cases.length * 2);
  for (const [name, html] of Object.entries(saved)) {
    assert.ok(html.length > 500, `${name} drew nothing`);
    assert.equal(drawn[name], html, name);
  }
});
