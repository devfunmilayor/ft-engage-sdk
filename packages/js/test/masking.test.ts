import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { redactText } from '../src/index.ts';

const fixture = JSON.parse(readFileSync(new URL('../../contracts/fixtures/conformance/masking.json', import.meta.url), 'utf8'));

test('conformance: masking is the same on every platform', () => {
  for (const c of fixture.cases) assert.equal(redactText(c.in, c.max ?? 120), c.out, c.in);
});
