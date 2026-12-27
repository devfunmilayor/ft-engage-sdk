import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import { parseSize, resolveSize } from '../src/adapt/size.ts';
import type { SizeWindow } from '../src/adapt/size.ts';

const cases = JSON.parse(
  readFileSync(new URL('../../contracts/fixtures/conformance/in_app_size.json', import.meta.url), 'utf8'),
) as { name: string; size: unknown; layout: string; window: SizeWindow; expected: unknown }[];

for (const c of cases) {
  test(c.name, () => assert.deepEqual(resolveSize(parseSize(c.size), c.layout, c.window), c.expected));
}

const draw = async (size: unknown) => {
  const { parseHTML } = await import('linkedom');
  const { drawDesign } = await import('../src/in_app_design_view.ts');
  const { parseDesign } = await import('../src/in_app_design.ts');
  const { document, window } = parseHTML('<html><body></body></html>');
  Object.assign(window, { innerWidth: 390, innerHeight: 800 });
  Object.defineProperty(document, 'defaultView', { value: window, configurable: true });
  const design = parseDesign({ layout: 'modal', pages: [{ blocks: [{ type: 'heading', text: 'Hello' }] }], ...(size ? { size } : {}) })!;
  const drawn = drawDesign(document as unknown as Document, { id: 'm' } as never, design, {
    look: {},
    base: { onAction: () => false, copy: () => undefined, pushPermission: () => undefined, openUrl: () => undefined, deepLink: () => undefined } as never,
    track: () => undefined,
    tapped: () => undefined,
    done: () => undefined,
  });
  const css = drawn.host.shadowRoot?.querySelector('style')?.textContent ?? '';
  drawn.destroy(false);
  return css;
};

test('the web draws a chosen size, with the close button outside the scrolling part', async () => {
  const css = await draw({ phone: { width: { pct: 80 }, height: { pct: 50 }, radius: 4 } });
  assert.ok(css.includes('.wrap.wrap .card{width:312px;max-width:100%;height:400px;max-height:100%}'));
  assert.ok(css.includes('.wrap .pages{min-height:0;overflow:auto'));
  assert.ok(css.includes('width:44px;height:44px'));
});

test('the web draws a message without a size as it always did', async () => {
  const css = await draw(null);
  assert.ok(!css.includes('.wrap.wrap'));
});
