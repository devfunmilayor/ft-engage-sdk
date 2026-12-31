import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import { parseBlockBox, resolveElementSize } from '../src/adapt/element_size.ts';

const cases = JSON.parse(
  readFileSync(new URL('../../contracts/fixtures/conformance/in_app_element_size.json', import.meta.url), 'utf8'),
) as { name: string; box: unknown; type: string; windowWidth: number; room: number; textScale: number; expected: unknown }[];

for (const c of cases) {
  test(c.name, () => assert.deepEqual(resolveElementSize(parseBlockBox(c.box), c.type, c.windowWidth, c.room, c.textScale), c.expected));
}

const draw = async (blocks: unknown[], extra: Record<string, unknown> = {}) => {
  const { parseHTML } = await import('linkedom');
  const { drawDesign } = await import('../src/in_app_design_view.ts');
  const { parseDesign } = await import('../src/in_app_design.ts');
  const { document, window } = parseHTML('<html><body></body></html>');
  Object.assign(window, { innerWidth: 390, innerHeight: 800 });
  Object.defineProperty(document, 'defaultView', { value: window, configurable: true });
  const design = parseDesign({ layout: 'modal', pages: [{ blocks }], ...extra })!;
  const drawn = drawDesign(document as unknown as Document, { id: 'm' } as never, design, {
    look: {},
    base: { onAction: () => false, copy: () => undefined, pushPermission: () => undefined, openUrl: () => undefined, deepLink: () => undefined } as never,
    track: () => undefined,
    tapped: () => undefined,
    done: () => undefined,
  });
  const styles = Array.from(drawn.host.shadowRoot!.querySelectorAll('.btn, h2')).map((n) => (n as Element).getAttribute('style'));
  drawn.destroy(false);
  return styles;
};

const button = (label: string, box?: unknown) => ({ type: 'button', label, actions: [{ type: 'close' }], ...(box ? { box } : {}) });

test('the web sizes only the block that asked', async () => {
  const styles = await draw([{ type: 'heading', text: 'Hi' }, button('Buy', { phone: { width: 150, height: 90 } }), button('Later')]);
  assert.equal(styles[0], null);
  assert.equal(styles[1], 'width:min(150px,100%);margin-inline-start:auto;margin-inline-end:auto;min-height:90px;padding-top:2px;padding-bottom:2px');
  assert.equal(styles[2], null);
});
