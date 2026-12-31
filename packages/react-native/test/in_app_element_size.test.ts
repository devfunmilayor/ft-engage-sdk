import test from 'node:test';
import assert from 'node:assert/strict';
import type { DesignBlock } from '@ft-engage/sdk';
import { sizedBlock } from '../src/in_app_element.ts';

const button: DesignBlock = { type: 'button', label: 'Buy', style: 'primary', actions: [{ type: 'close' }] };
const phone = { width: 390, fontScale: 1.5 };

test('a block without a size is drawn as before', () => {
  assert.equal(sizedBlock(button, phone, false), null);
});

test('a sized block keeps inside the screen and grows with the text size', () => {
  const sized = sizedBlock({ ...button, box: { phone: { width: 150, height: 60, gap: 4 }, wide: { width: 300 } } }, phone, false)!;
  assert.equal(sized.height, 90);
  assert.deepEqual(sized.wrap, { width: 150, maxWidth: '100%', alignSelf: 'center', marginTop: 4 });
  const wide = sizedBlock({ ...button, box: { phone: { widthPct: 50 }, wide: { width: 300 } } }, { width: 800 }, true)!;
  assert.deepEqual(wide.wrap, { width: 300, maxWidth: '100%', alignSelf: 'flex-start' });
});
