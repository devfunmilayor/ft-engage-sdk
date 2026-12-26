import './support/render.ts';
import test from 'node:test';
import assert from 'node:assert/strict';

const { fontStyle } = await import('../src/in_app_font.ts');

test('a block asks for nothing and nothing is added', () => {
  assert.deepEqual(fontStyle(undefined, 14), {});
});

test('a named font is used only when the app lists it', () => {
  assert.deepEqual(fontStyle({ family: 'Inter', weight: 600, size: 20, lineHeight: 1.2 }, 14, { Inter: 'Inter-Regular' }), { fontFamily: 'Inter-Regular', fontWeight: '600', fontSize: 20, lineHeight: 24 });
  assert.deepEqual(fontStyle({ family: 'Inter', italic: true }, 14), { fontStyle: 'italic' });
});
