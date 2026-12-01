import test from 'node:test';
import assert from 'node:assert/strict';
import { parseHTML } from 'linkedom';
import { FtEngage, MemoryStorage } from '../src/index.ts';
import { consentChoices, mountConsentBanner } from '../src/consent_banner.ts';

const rig = async (online = true) => {
  const calls: Array<{ path: string; body: any }> = [];
  let up = online;
  const engage = await FtEngage.init({
    publicKey: 'pk_test_abc', endpoint: 'https://api.example.com', platform: 'web', storage: new MemoryStorage(), flushIntervalMs: null, inApp: false,
    fetch: async (url, init) => {
      const path = new URL(url).pathname;
      if (!up) throw new Error('offline');
      calls.push({ path, body: init.body ? JSON.parse(init.body) : null });
      if (path === '/v1/consent') {
        const purposes = JSON.parse(init.body!).purposes as Record<string, boolean>;
        return { status: 200, text: async () => JSON.stringify({ receipts: Object.entries(purposes).map(([purpose, v], i) => ({ id: `r${i}`, purpose, status: v ? 'granted' : 'denied', at: '2026-12-01T10:00:00.000Z', url: `https://api.example.com/privacy/receipts/p/r${i}?s=x` })) }) };
      }
      return { status: 200 };
    },
  });
  return { engage, calls, online: (v: boolean) => (up = v) };
};

test('consent choices become receipts, and are kept and sent later when offline', async () => {
  const r = await rig();
  const receipts = await r.engage.recordConsent({ analytics: true, marketing_email: false }, { language: 'en-NG' });
  assert.deepEqual(receipts?.map((x) => [x.purpose, x.status]), [['analytics', 'granted'], ['marketing_email', 'denied']]);
  const sent = r.calls.find((c) => c.path === '/v1/consent')!.body;
  assert.deepEqual(sent, { installId: r.engage.id, purposes: { analytics: true, marketing_email: false }, language: 'en-NG' });
  r.online(false);
  assert.equal(await r.engage.recordConsent({ analytics: false }), null);
  r.online(true);
  await r.engage.flush(true);
  assert.deepEqual(r.calls.filter((c) => c.path === '/v1/consent').map((c) => c.body.purposes), [{ analytics: true, marketing_email: false }, { analytics: false }]);
});

const page = () => {
  const { document, window } = parseHTML('<!doctype html><html><body><main>Shop</main></body></html>');
  const store = new Map<string, string>();
  (window as any).localStorage = { getItem: (k: string) => store.get(k) ?? null, setItem: (k: string, v: string) => store.set(k, v) };
  return document as unknown as Document;
};

test('the banner sits at the top with Accept and Reject side by side, records the choice, and can be reopened', async () => {
  const r = await rig();
  const doc = page();
  const decided: Array<Record<string, boolean>> = [];
  const reopen = mountConsentBanner(r.engage, {
    organisation: 'Kudi Wallet Ltd',
    policyUrl: 'https://kudi.example/privacy',
    purposes: [{ key: 'analytics', label: 'Analytics' }, { key: 'marketing', label: 'Marketing', description: 'Offers you might like' }],
    document: doc,
    onDecided: (c) => decided.push(c),
  });
  const host = doc.querySelector('[data-engage-consent]') as any;
  assert.ok(host, 'shown before any choice');
  assert.equal(doc.body.firstElementChild, host, 'first in the page, no scrolling needed');
  const root = host.shadowRoot ?? host;
  const buttons = [...root.querySelectorAll('button')].map((b: any) => b.textContent);
  assert.deepEqual(buttons, ['Accept all', 'Reject all', 'Choose']);
  assert.match(root.querySelector('.t').textContent, /Kudi Wallet Ltd uses cookies/);
  assert.equal(root.querySelector('a').getAttribute('href'), 'https://kudi.example/privacy');
  root.querySelector('[data-act="choose"]').dispatchEvent(new (doc.defaultView as any).Event('click'));
  root.querySelector('input[data-key="analytics"]').checked = true;
  root.querySelector('[data-act="choose"]').dispatchEvent(new (doc.defaultView as any).Event('click'));
  assert.deepEqual(decided, [{ analytics: true, marketing: false }]);
  assert.equal(doc.querySelector('[data-engage-consent]'), null, 'gone once decided');
  assert.deepEqual(consentChoices(doc), { analytics: true, marketing: false });
  await new Promise((res) => setTimeout(res, 10));
  assert.deepEqual(r.calls.filter((c) => c.path === '/v1/consent').map((c) => c.body.purposes), [{ analytics: true, marketing: false }]);
  mountConsentBanner(r.engage, { organisation: 'Kudi', purposes: [{ key: 'analytics', label: 'Analytics' }], document: doc });
  assert.equal(doc.querySelector('[data-engage-consent]'), null, 'not shown again once decided');
  reopen();
  const again = doc.querySelector('[data-engage-consent]') as any;
  assert.ok(again, 'the person can change their mind');
  assert.equal((again.shadowRoot ?? again).querySelector('input[data-key="analytics"]').hasAttribute('checked'), true, 'the earlier choice is ticked');
});
