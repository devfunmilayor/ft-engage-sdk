import test from 'node:test';
import assert from 'node:assert/strict';
import { bind } from '../src/bind.ts';

test('names in an alert are masked with Edge AI off', async () => {
  const store = new Map<string, string>([['ft_engage.screen.strict', 'off']]);
  const sent: any[] = [];
  const alert = { alert: (_title: string, _message?: string) => undefined };
  const { engage, stop } = await bind(
    {
      publicKey: 'pk_test_rn',
      endpoint: 'https://api.example.com',
      flushIntervalMs: null,
      links: false,
      fetch: async (url: string, init: { body?: string }) => {
        if (new URL(url).pathname === '/v1/events') sent.push(...JSON.parse(init.body ?? '{}').events);
        return { status: 200 };
      },
    },
    {
      os: 'android',
      alert,
      appState: { addEventListener: () => ({ remove: () => undefined }) },
      linking: { getInitialURL: async () => null, addEventListener: () => ({ remove: () => undefined }) },
      errorUtils: { getGlobalHandler: () => () => undefined, setGlobalHandler: () => undefined },
      asyncStorage: {
        getItem: async (k: string) => store.get(k) ?? null,
        setItem: async (k: string, v: string) => void store.set(k, v),
        removeItem: async (k: string) => void store.delete(k),
      },
    },
  );
  engage.screen('Transfer');
  alert.alert('Pay Chiamaka Okonkwo', 'Transfer to Adeyemi Balogun failed');
  await engage.flush(true);
  stop();
  const all = JSON.stringify(sent);
  assert.ok(sent.some((e) => e.name === 'ui.error_shown'), all);
  for (const name of ['Chiamaka', 'Okonkwo', 'Adeyemi', 'Balogun']) assert.ok(!all.includes(name), `${name} left the device: ${all}`);
});
