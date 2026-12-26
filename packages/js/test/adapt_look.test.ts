import test from 'node:test';
import assert from 'node:assert/strict';
import { readdirSync, readFileSync } from 'node:fs';
import { parseDesign } from '../src/in_app_design.ts';
import { contrastRatio, ensureContrast } from '../src/adapt/color.ts';
import { resolveLook } from '../src/adapt/resolve.ts';

const dir = new URL('../../contracts/fixtures/adapt/', import.meta.url);
const files = readdirSync(dir).sort();

test('there are shared fixtures to run', () => {
  assert.ok(files.length > 30);
});

for (const file of files) {
  test(`adapt fixture ${file}`, () => {
    const fixture = JSON.parse(readFileSync(new URL(file, dir), 'utf8'));
    assert.deepEqual(resolveLook(parseDesign(fixture.design)!, fixture.env), fixture.look);
  });
}

test('a fully failing colour pair lands on black or white', () => {
  assert.equal(ensureContrast('#777777', '#777777', 7), '#000000');
  assert.ok(Math.abs(contrastRatio('#000000', '#FFFFFF') - 21) < 1e-9);
});

test('the new keys change nothing a released SDK draws', () => {
  const design = (extra: boolean) => ({
    layout: 'modal',
    ...(extra ? { adapt: 1 } : {}),
    pages: [{ blocks: [{ type: 'text', text: 'Hi', ...(extra ? { align: 'justify' } : {}) }, { type: 'button', label: 'Go', actions: [{ type: 'close' }], ...(extra ? { row: 1 } : {}) }] }],
    style: { accent: '#0B7A5A', ...(extra ? { dark: { accent: '#7BD8C0', buttonText: '#0A0B0E' } } : {}) },
  });
  const plain = parseDesign(design(false))!;
  const rich = parseDesign(design(true))!;
  const stripped = { ...rich, adapt: undefined, style: { ...rich.style, dark: undefined }, pages: rich.pages.map((p) => ({ blocks: p.blocks.map(({ align: _a, row: _r, ...b }) => b) })) };
  assert.deepEqual(JSON.parse(JSON.stringify(stripped)), JSON.parse(JSON.stringify(plain)));
  assert.equal(rich.adapt, 1);
  assert.equal(plain.adapt, undefined);
});
