// How saved messages (no `adapt: 1`) are drawn, recorded on the 0.37.0 renderer before adaptive drawing was added.
// Record again only for a deliberate change: RECORD_LEGACY=1 node --test test/legacy_look.test.ts
import { render } from './support/render.ts';
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { FtEngage, MemoryStorage } from '@ft-engage/sdk';
import { cases } from '../../js/test/support/legacy_designs.ts';
import { device } from './support/react_native_stub.ts';

const { EngageInApp } = await import('../src/in_app_view.ts');
const file = fileURLToPath(new URL('./fixtures/legacy_look.json', import.meta.url).href);

const draw = async (msg: Record<string, unknown>, dark: boolean, style?: Record<string, unknown>) => {
  device.dark = dark;
  const feed = JSON.stringify({ messages: [msg] });
  const engage = await FtEngage.init({
    publicKey: 'pk_test_legacy',
    endpoint: 'https://api.example.com',
    platform: 'android',
    storage: new MemoryStorage(),
    flushIntervalMs: null,
    timezone: 'Africa/Lagos',
    shareDesign: false,
    fetch: async () => ({ status: 200, text: async () => feed }),
  });
  await engage.inApp!.refresh(true);
  const view = render(EngageInApp, { engage, ...(style ? { style } : {}) });
  await view.settle();
  engage.track('promo.seen');
  await view.settle();
  const tree = view.snapshot();
  view.unmount();
  engage.close();
  return JSON.stringify(tree);
};

const styled = { accent: '#AA0000', background: '#FAFAFA', text: '#111111', radius: 4 };

test('saved messages are drawn exactly as before', async () => {
  const drawn: Record<string, string> = {};
  for (const [name, msg] of cases) {
    drawn[name] = await draw(msg, false);
    drawn[`${name}+dark`] = await draw(msg, true);
    drawn[`${name}+style`] = await draw(msg, false, styled);
  }
  if (process.env.RECORD_LEGACY) writeFileSync(file, `${JSON.stringify(drawn, null, 1)}\n`);
  const saved = JSON.parse(readFileSync(file, 'utf8')) as Record<string, string>;
  assert.equal(Object.keys(saved).length, cases.length * 3);
  for (const [name, tree] of Object.entries(saved)) {
    assert.ok(tree.length > 300, `${name} drew nothing`);
    assert.equal(drawn[name], tree, name);
  }
});
