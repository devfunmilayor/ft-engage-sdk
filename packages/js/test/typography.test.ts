import test from 'node:test';
import assert from 'node:assert/strict';
import { parseInbox } from '../src/inbox.ts';
import { parseDesign } from '../src/in_app_design.ts';
import { fontCss, parseFont } from '../src/in_app_font.ts';

test('a font object is read and bad parts are dropped', () => {
  assert.deepEqual(parseFont({ family: 'Inter', weight: 600, size: 22, italic: true }), { family: 'Inter', weight: 600, size: 22, italic: true });
  assert.equal(parseFont({ family: 'a;color:red', size: 200 }), null);
  const d = parseDesign({ layout: 'modal', pages: [{ blocks: [{ type: 'heading', text: 'Hi', font: { size: 24 } }, { type: 'divider', font: { size: 24 } }] }] })!;
  assert.deepEqual(d.pages[0]!.blocks.map((b) => b.font), [{ size: 24 }, undefined]);
});

test('css sizes follow the text size setting and a named font keeps the app font behind it', () => {
  assert.equal(fontCss({ family: 'Inter', weight: 700, size: 24, lineHeight: 1.2, letterSpacing: -0.5 }, 'App,sans-serif'), 'font-family:"Inter",App,sans-serif;font-weight:700;font-size:1.5rem;line-height:1.2;letter-spacing:-0.5px');
  assert.match(fontCss({ family: 'serif' }, 'x'), /^font-family:Georgia/);
});

test('an inbox message carries how its title and text are set', () => {
  const [m] = parseInbox({ messages: [{ id: '1', title: 'T', style: { title: { weight: 800 }, body: {} } }] }).messages;
  assert.deepEqual([m!.titleFont, m!.bodyFont], [{ weight: 800 }, undefined]);
});
