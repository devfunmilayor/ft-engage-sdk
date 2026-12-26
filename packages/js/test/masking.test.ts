import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { redactText } from '../src/index.ts';
import { sensitiveSpans } from '../src/sensitive.ts';

const fixture = JSON.parse(readFileSync(new URL('../../contracts/fixtures/conformance/masking.json', import.meta.url), 'utf8'));

test('conformance: masking is the same on every platform', () => {
  for (const c of fixture.cases) assert.equal(redactText(c.in, c.max ?? 120), c.out, c.in);
});

test('conformance: the covered parts are the same on every platform', () => {
  const spans = JSON.parse(readFileSync(new URL('../../contracts/fixtures/conformance/sensitive_spans.json', import.meta.url), 'utf8'));
  for (const c of spans.cases) assert.deepEqual(sensitiveSpans(c.in).map(([a, b]) => c.in.slice(a, b)), c.covered, c.in);
});
