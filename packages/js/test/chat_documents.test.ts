import test from 'node:test';
import assert from 'node:assert/strict';
import { ATTACH_ACCEPT, documentMime } from '../src/chat/documents.ts';

const DOCX = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';

test('documents the chat accepts are recognised by type or by name, and nothing else is', () => {
  assert.equal(documentMime('contract.docx', ''), DOCX, 'a browser that gives no type is read by name');
  assert.equal(documentMime('CONTRACT.DOCX', 'application/octet-stream'), DOCX, 'any case');
  assert.equal(documentMime('x', DOCX), DOCX);
  assert.equal(documentMime('data.csv', 'application/vnd.ms-excel'), 'text/csv', 'Windows reports csv as an Excel type');
  assert.equal(documentMime('notes.txt', 'text/plain'), 'text/plain');
  assert.equal(documentMime('deck.pptx', ''), 'application/vnd.openxmlformats-officedocument.presentationml.presentation');
  for (const bad of ['setup.exe', 'archive.zip', 'page.html', 'logo.svg', 'script.js', 'noextension']) assert.equal(documentMime(bad, ''), null, bad);
  assert.ok(ATTACH_ACCEPT.includes('.docx') && ATTACH_ACCEPT.includes('image/png'));
  assert.ok(!ATTACH_ACCEPT.includes('zip') && !ATTACH_ACCEPT.includes('html'));
});
