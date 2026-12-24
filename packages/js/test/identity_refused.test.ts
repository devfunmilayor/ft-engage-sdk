import test from 'node:test';
import assert from 'node:assert/strict';
import { FtEngage } from '../src/client.ts';

const reply = (status: number, body: unknown) => ({ status, text: async () => JSON.stringify(body) });

const server = (mode: 'sync' | 'old' | 'rest', delivered: string[]) => async (url: string, init: { body: string }) => {
  if (url.endsWith('/v1/identify')) return reply(401, { error: 'identity_expired' });
  if (url.endsWith('/v1/events')) delivered.push('events');
  if (!url.endsWith('/v1/graphql')) return reply(200, {});
  if (mode === 'rest') return reply(404, {});
  const { input } = JSON.parse(init.body).variables;
  const identify = !!input.identify;
  const stopped = mode === 'old' && identify;
  if (!stopped && input.events) delivered.push('events');
  const done = { register: !!input.register, logout: false, identify: identify && !stopped, identifyError: identify && !stopped ? 'identity_expired' : null, consents: 0, issues: 0, events: !stopped && !!input.events };
  return reply(200, { data: { sync: { done, stopped: stopped ? { step: 'identify', status: 401 } : null } } });
};

for (const mode of ['sync', 'old', 'rest'] as const) {
  test(`a refused identity proof does not hold back events (${mode})`, async () => {
    const delivered: string[] = [];
    const refused: string[] = [];
    const engage = await FtEngage.init({
      publicKey: 'pk_test_js', endpoint: 'https://api.example.com', platform: 'web', flushIntervalMs: null, inApp: false, encrypt: false,
      fetch: server(mode, delivered) as never, onIdentityRefused: (reason) => refused.push(reason),
    });
    await engage.track('transfer.sent');
    await engage.identify('ada', { userHash: 'a'.repeat(64) });
    await engage.flush(true);
    assert.equal(refused.length, 1);
    assert.ok(delivered.length > 0);
  });
}
