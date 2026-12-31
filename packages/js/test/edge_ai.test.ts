import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { StruggleModel, StruggleTracker, TextModel, buckets, features, loadModels, maskNames, normalise } from '../src/edge_ai.ts';

const dir = new URL('../../contracts/fixtures/edge_ai/', import.meta.url);
const read = (name: string) => readFileSync(new URL(name, dir), 'utf8');
const json = (name: string) => JSON.parse(read(name));

test('features match the shared vectors exactly', () => {
  const { buckets: size, vectors } = json('features.json');
  for (const v of vectors) {
    assert.equal(normalise(v.text), v.normalised, v.text);
    assert.deepEqual(features(v.text), v.features, v.text);
    assert.deepEqual(buckets(v.text, size), v.buckets, v.text);
  }
});

for (const name of ['error-meaning', 'screen-kind', 'person-name']) {
  test(`${name} gives the shared labels and confidences`, () => {
    const model = new TextModel(json(`${name}.json`));
    for (const c of json(`${name}.cases.json`).cases) {
      const p = model.predict(c.text);
      assert.equal(p.label, c.label, c.text);
      assert.ok(Math.abs(p.confidence - c.confidence) < 1e-4, `${c.text}: ${p.confidence} vs ${c.confidence}`);
    }
  });
}

test('struggle scores match the shared cases', () => {
  const model = new StruggleModel(json('struggle.json'));
  for (const c of json('struggle.cases.json').cases) assert.ok(Math.abs(model.score(c.features) - c.score) < 1e-4, JSON.stringify(c));
});

test('names are masked in runs or after a greeting, and screen words are left alone', () => {
  const names = new TextModel(json('person-name.json'));
  assert.equal(maskNames(names, 'Hi Chiamaka, welcome back'), 'Hi ••••••••, welcome back');
  assert.equal(maskNames(names, 'Paid to Adeyemi Okonkwo today'), 'Paid to ••••••• ••••••• today');
  assert.equal(maskNames(names, 'Transfer Balance Settings'), 'Transfer Balance Settings');
});

test('a struggling visit crosses the line once', () => {
  const t = new StruggleTracker();
  t.enter('sign_in', 0);
  t.kind = 'sign_in';
  t.error('Incorrect password', 5_000);
  t.changed(10_000);
  t.error('Incorrect password', 40_000);
  const model = new StruggleModel(json('struggle.json'));
  const score = model.score(t.input(100_000));
  assert.ok(score > 0.7, String(score));
  assert.equal(t.crossed(score), true);
  assert.equal(t.crossed(score), false);
});

const memory = () => {
  const m = new Map<string, string>();
  return { m, get: async (k: string) => m.get(k) ?? null, set: async (k: string, v: string) => void m.set(k, v), remove: async (k: string) => void m.delete(k) };
};

test('models load once, are checked against the manifest, kept for offline use and removed when the project turns AI off', async () => {
  const files: Record<string, string> = {};
  const models = ['error-meaning', 'screen-kind', 'person-name', 'struggle'].map((name) => {
    files[name] = read(`${name}.json`);
    return { name, version: 1, sha256: createHash('sha256').update(files[name]).digest('hex') };
  });
  models[2]!.sha256 = '0'.repeat(64);
  const store = memory();
  let downloads = 0;
  let status = 200;
  const source = {
    ...store,
    manifest: async () => ({ status, body: status === 200 ? JSON.stringify({ models, help: { network: { title: 'Offline?', body: 'Try again on Wi-Fi.' } } }) : null }),
    model: async (name: string) => {
      downloads += 1;
      return files[name] ?? null;
    },
  };
  const first = await loadModels(source);
  assert.ok(first?.errors && first.screens && first.struggle);
  assert.equal(first!.names, null, 'a file whose hash does not match is never used');
  assert.equal(first!.help.network!.title, 'Offline?');
  assert.equal(first!.help.server!.title, 'It is not you, it is us');
  const before = downloads;
  source.manifest = async () => {
    throw new Error('offline');
  };
  const offline = await loadModels(source);
  assert.equal(offline?.errors?.predict('No internet connection').label, 'network');
  assert.equal(downloads, before + 1, 'only the file that failed its check is fetched again');
  source.manifest = async () => ({ status: 403, body: null });
  assert.equal(await loadModels(source), null);
  assert.equal([...store.m.keys()].filter((k) => k.startsWith('ai.')).length, 0);
});

import { FtEngage, InAppEngine, MemoryStorage } from '../src/index.ts';

const serving = () => {
  const files: Record<string, string> = {};
  const models = ['error-meaning', 'screen-kind', 'person-name', 'struggle'].map((name) => {
    files[name] = read(`${name}.json`);
    return { name, version: 1, sha256: createHash('sha256').update(files[name]).digest('hex') };
  });
  return { files, manifest: JSON.stringify({ models, help: {} }) };
};

test('with Edge AI on, events carry labels, names are masked, and a struggling person gets help on the spot', async () => {
  const { files, manifest } = serving();
  const sent: any[] = [];
  let clock = new Date('2026-12-01T10:00:00Z');
  const storage = new MemoryStorage();
  await storage.set('screen.strict', 'off');
  const engage = await FtEngage.init({
    publicKey: 'pk_test_abc',
    endpoint: 'https://api.example.com',
    platform: 'web',
    storage,
    flushIntervalMs: null,
    inApp: false,
    ai: true,
    now: () => clock,
    fetch: async (url, init) => {
      const path = new URL(url).pathname;
      if (path === '/v1/models') return { status: 200, text: async () => manifest };
      const m = /^\/v1\/models\/([a-z-]+)\/1$/.exec(path);
      if (m) return { status: 200, text: async () => files[m[1]!]! };
      if (path === '/v1/events') sent.push(...JSON.parse(init.body!).events);
      return { status: 200 };
    },
  });
  await engage.loadAi();
  const shown: string[] = [];
  engage.inApp = new InAppEngine({ storage: new MemoryStorage(), now: () => clock, track: () => undefined, fetch: async () => null });
  engage.inApp.subscribe((m) => shown.push(m.title));
  engage.screen('LoginPage');
  engage.content({ title: 'Welcome back Chiamaka Okonkwo', fields: [{ label: 'Email address', filled: true }, { label: 'Password', filled: true }], buttons: ['Sign in', 'Forgot password?'] });
  clock = new Date(clock.getTime() + 20_000);
  engage.content({ title: 'Welcome back Chiamaka Okonkwo', buttons: ['Sign in'], errors: [{ where: 'banner', message: 'Incorrect email or password' }] });
  clock = new Date(clock.getTime() + 60_000);
  engage.content({ title: 'Welcome back Chiamaka Okonkwo', buttons: ['Sign in'], errors: [{ where: 'field', message: 'Your password no correct' }] });
  clock = new Date(clock.getTime() + 90_000);
  engage.content({ title: 'Welcome back Chiamaka Okonkwo', buttons: ['Sign in'], errors: [{ message: 'Incorrect email or password', where: 'dialog' }] });
  await engage.flush(true);
  const changed = sent.find((e) => e.name === 'screen.changed');
  assert.equal(changed.props.ai_kind, 'sign_in');
  assert.equal(changed.props.ai_v, 'screen-kind@1');
  assert.ok(!JSON.stringify(sent).includes('Chiamaka'), 'names never leave the device');
  const errors = sent.filter((e) => e.name === 'ui.error_shown');
  assert.deepEqual(errors.map((e) => e.props.ai_code), ['wrong_credentials', 'wrong_credentials', 'wrong_credentials']);
  const struggle = sent.filter((e) => e.name === 'ui.struggle');
  assert.equal(struggle.length, 1);
  assert.equal(struggle[0].props.ai_code, 'wrong_credentials');
  assert.ok(struggle[0].props.score >= 0.7);
  assert.deepEqual(shown, ['Trouble signing in?']);
});

test('with Edge AI off, nothing is downloaded and events carry no labels', async () => {
  const paths: string[] = [];
  const engage = await FtEngage.init({
    publicKey: 'pk_test_abc', endpoint: 'https://api.example.com', platform: 'web', storage: new MemoryStorage(), flushIntervalMs: null, inApp: false,
    fetch: async (url) => {
      paths.push(new URL(url).pathname);
      return { status: 200 };
    },
  });
  engage.screen('Login');
  engage.content({ title: 'Welcome back', errors: [{ where: 'banner', message: 'Incorrect password' }] });
  await engage.flush(true);
  assert.ok(!paths.some((p) => p.startsWith('/v1/models')));
  assert.equal(engage.ai, null);
});

import { sha256Plain } from '../src/edge_ai.ts';

test('the plain SHA-256 used where WebCrypto is missing matches the platform one', () => {
  for (const text of ['', 'abc', 'a'.repeat(55), 'a'.repeat(56), 'a'.repeat(64), read('struggle.json'), read('person-name.json')]) {
    assert.equal(sha256Plain(new TextEncoder().encode(text)), createHash('sha256').update(text).digest('hex'));
  }
});

import { HELP_INSTRUCTIONS, cleanAnswer, explainError } from '../src/edge_ai.ts';

test('the help agent asks the device model with masked text and falls back to the prepared help', async () => {
  const names = new TextModel(json('person-name.json'));
  const errors = new TextModel(json('error-meaning.json'));
  const models = { errors, screens: null, names, struggle: null, help: { wrong_credentials: { title: 'Forgot your PIN?', body: 'Tap Forgot PIN to reset it.' } } as any };
  const asked: string[] = [];
  const model = {
    answer: async (instructions: string, prompt: string) => {
      asked.push(instructions, prompt);
      return '  Your PIN was not accepted.   Tap Forgot PIN to set a new one. ';
    },
  };
  const written = await explainError('Hi Chiamaka, your PIN no correct', models, model);
  assert.deepEqual(written, { code: 'wrong_credentials', title: 'Forgot your PIN?', answer: 'Your PIN was not accepted. Tap Forgot PIN to set a new one.', source: 'device_model' });
  assert.equal(asked[0], HELP_INSTRUCTIONS);
  assert.ok(!asked[1]!.includes('Chiamaka'));
  assert.ok(asked[1]!.includes('Guidance: Forgot your PIN?. Tap Forgot PIN to reset it.'));
  const leaky = await explainError('Your PIN no correct', models, { answer: async () => 'Your PIN 1234 is wrong' });
  assert.equal(leaky.source, 'prepared', 'an answer with numbers in it is never shown');
  const slow = await explainError('Your PIN no correct', models, { answer: () => new Promise((r) => setTimeout(() => r('late'), 200)) }, 20);
  assert.equal(slow.answer, 'Tap Forgot PIN to reset it.');
  const none = await explainError('Something went wrong', null, null);
  assert.deepEqual([none.code, none.source], ['unknown', 'prepared']);
  assert.equal(cleanAnswer('a'.repeat(400))!.length <= 320, true);
});
