import test from 'node:test';
import assert from 'node:assert/strict';
import { parseHTML } from 'linkedom';
import { snapshotDom } from '../src/dom_frame.ts';
import { FtEngage, MemoryStorage } from '../src/index.ts';

const page = () =>
  parseHTML(`<!doctype html><html lang="en"><head><style>.hero{color:#123}</style></head><body>
    <h1 class="hero">Welcome back</h1>
    <p id="who">Signed in as ada@example.com</p>
    <form><input id="email" type="email" value="ada@example.com"><input type="password" value="hunter2"><textarea>my secret note</textarea></form>
    <div data-engage-sensitive><span>Account 0123456789</span></div>
    <img src="https://cdn.example.com/a.png" srcset="x 2x">
    <iframe src="https://pay.example.com"></iframe>
    <button onclick="steal()">Pay</button>
    <a href="javascript:alert(1)">bad</a>
    <script>window.secret = 1</script>
  </body></html>`).document;

const decode = (data: string) => JSON.parse(new TextDecoder().decode(Uint8Array.from(atob(data), (c) => c.charCodeAt(0))));

test('the page leaves the device masked: inputs, sensitive areas, frames, scripts and personal text never do', () => {
  const shot = snapshotDom(page() as unknown as Document, 'inputs', 5000);
  assert.ok(shot);
  assert.equal(shot!.mime, 'application/vnd.ft-engage.dom+json');
  const raw = new TextDecoder().decode(Uint8Array.from(atob(shot!.data), (c) => c.charCodeAt(0)));
  for (const secret of ['ada@example.com', 'hunter2', 'my secret note', '0123456789', 'window.secret', 'steal()', 'javascript:', 'pay.example.com']) {
    assert.equal(raw.includes(secret), false, `"${secret}" must not leave the device`);
  }
  const snap = decode(shot!.data);
  assert.match(snap.body, /Welcome back/, 'plain words stay');
  assert.match(snap.body, /<p id="who">[█ ]+<\/p>/, 'text holding personal data becomes bars');
  assert.equal((snap.body.match(/data-engage-mask/g) ?? []).length, 5, 'three inputs, the sensitive area and the iframe are boxes');
  assert.match(snap.body, /cdn\.example\.com\/a\.png/);
  assert.doesNotMatch(snap.body, /srcset/);
  assert.match(snap.css, /\.hero/);
});

test('at the text level all words become bars, and at the structure level images too', () => {
  const text = decode(snapshotDom(page() as unknown as Document, 'text', 5000)!.data);
  assert.doesNotMatch(text.body, /Welcome back/);
  const structure = decode(snapshotDom(page() as unknown as Document, 'structure', 5000)!.data);
  assert.doesNotMatch(structure.body, /cdn\.example\.com/);
});

test('a snapshot that runs past its budget is dropped', () => {
  assert.equal(snapshotDom(page() as unknown as Document, 'inputs', -1), null);
});

test('web frames ride the same rules: error frames go at once with the clean frame before, the rest wait', async () => {
  const sent: Array<{ path: string; body: any }> = [];
  const engage = await FtEngage.init({
    publicKey: 'pk_test_abc',
    endpoint: 'https://api.example.com',
    platform: 'web',
    storage: new MemoryStorage(),
    flushIntervalMs: null,
    inApp: false,
    timezone: 'Africa/Lagos',
    frames: { minGapMs: 0, everythingOnMobileData: false },
    unmetered: () => false,
    fetch: async (url, init) => (sent.push({ path: new URL(url).pathname, body: JSON.parse(init.body ?? '{}') }), { status: 200 }),
  });
  engage.screen('/sign-in');
  const shot = snapshotDom(page() as unknown as Document, 'inputs', 5000)!;
  await engage.frameTaken(shot, 'screen');
  assert.equal(sent.filter((s) => s.path === '/v1/replay/frames').length, 0);
  await engage.frameTaken({ ...shot, hash: 'ffffffffffffffff' }, 'error', 'Incorrect email or password');
  assert.equal(sent.filter((s) => s.path === '/v1/replay/frames').length, 2);
  const chunk = sent.find((s) => s.path === '/v1/replay')!.body;
  assert.deepEqual(chunk.events.map((e: any) => e.k), ['screen', 'frame', 'frame']);
  assert.equal(chunk.events[2].err, 'Incorrect email or password');
  assert.equal(chunk.events[1].kind, 'dom');
});

test('the default level shows the page and covers only what is sensitive', () => {
  const doc = parseHTML(
    '<html><head></head><body><p>Balance ₦250,000.00</p><p>Sent to ada@example.com</p><label for="n">First name</label><input id="n" value="Ada"><input name="bvn" value="22345678901"><input type="password" value="hunter2"></body></html>',
  ).document;
  const shown = decode(snapshotDom(doc as unknown as Document, 'sensitive', 5000)!.data).body;
  assert.doesNotMatch(shown, /250,000/);
  assert.match(shown, /data-engage-bar="amount"/);
  assert.match(decode(snapshotDom(doc as unknown as Document, 'sensitive', 5000, true)!.data).body, /₦250,000\.00/);
  assert.match(shown, /value="Ada"/);
  assert.match(shown, /Sent to <span[^>]*data-engage-bar="text"/);
  assert.doesNotMatch(shown, /22345678901|hunter2|ada@example/);
});

test('no attribute or comment carries personal data off the page', () => {
  const doc = parseHTML(
    '<html><head></head><body><a href="mailto:ada@example.com" title="ada@example.com" aria-label="ada@example.com" data-x="ada@example.com">Write</a><!-- ada@example.com --><img src="https://cdn.example.com/a.png?u=ada%40example.com" alt="Ada Obi"><div data-state="open" data-owner="Ada Obi" title="Ada Obi"><svg><title>Ada Obi</title></svg></div><a href="/u/77?name=Ada">me</a></body></html>',
  ).document;
  const body = decode(snapshotDom(doc as unknown as Document, 'sensitive', 5000)!.data).body;
  assert.doesNotMatch(body, /ada@|ada%40|Ada Obi|name=Ada|mailto/);
  assert.match(body, /data-state="open"/);
  assert.match(body, /<a href="#">/);
});

test('a field or frame that is not on screen leaves no box', () => {
  const doc = parseHTML('<html><head></head><body><input type="file" id="f"><iframe id="i"></iframe><input type="hidden" value="x"></body></html>').document;
  (doc.body as any).getBoundingClientRect = () => ({ width: 400, height: 800 });
  for (const el of Array.from(doc.querySelectorAll('input,iframe'))) (el as any).getBoundingClientRect = () => ({ width: 0, height: 0 });
  const body = decode(snapshotDom(doc as unknown as Document, 'sensitive', 5000)!.data).body;
  assert.doesNotMatch(body, /data-engage-mask|#15171c/);
});

test('the page is the same whatever the hidden values are', () => {
  const page = (mail: string, amount: string) =>
    snapshotDom(parseHTML(`<html><head></head><body><p>To ${mail} now</p><p>₦${amount}</p><input type="password" value="${amount}"></body></html>`).document as unknown as Document, 'sensitive', 5000)!;
  assert.equal(page('ada@example.com', '250,000.00').data, page('somebody.longer@example.org', '9,875,000.55').data);
});
