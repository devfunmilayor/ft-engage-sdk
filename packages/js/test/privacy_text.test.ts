import test from 'node:test';
import assert from 'node:assert/strict';
import { parseHTML } from 'linkedom';
import { FtEngage, MemoryStorage } from '../src/index.ts';
import { pathScreen, readPage } from '../src/web.ts';
import { errorReport } from '../src/errors.ts';
import { readFileSync } from 'node:fs';
import { NAMES_MODEL } from '../src/names_model.ts';

test('the package carries the shared name model', () => {
  assert.deepEqual(NAMES_MODEL, JSON.parse(readFileSync(new URL('../../contracts/fixtures/edge_ai/person-name.json', import.meta.url), 'utf8')));
});

const NAMES = ['Chiamaka', 'Okonkwo', 'Adeyemi', 'Balogun'];

test('with Edge AI off, names are masked in everything read off a screen and in tap labels', async () => {
  const sent: any[] = [];
  const storage = new MemoryStorage();
  await storage.set('screen.strict', 'off');
  const engage = await FtEngage.init({
    publicKey: 'pk_test_abc',
    endpoint: 'https://api.example.com',
    platform: 'web',
    storage,
    flushIntervalMs: null,
    inApp: false,
    fetch: async (url, init) => {
      if (new URL(url).pathname === '/v1/events') sent.push(...JSON.parse(init.body!).events);
      return { status: 200 };
    },
  });
  engage.screen('Transfer');
  const change = engage.content({
    title: 'Welcome back Chiamaka Okonkwo',
    texts: ['Balance today', 'Paid to Adeyemi Balogun', 'Hi Chiamaka'],
    buttons: ['Send to Chiamaka Okonkwo', 'Send Money'],
    fields: [{ label: 'Note for Adeyemi Balogun', filled: false }],
    errors: [{ where: 'field', message: 'Chiamaka Okonkwo cannot receive this', field: 'Adeyemi Balogun' }],
    dialog: 'Pay Adeyemi Okonkwo',
  });
  engage.tap({ x: 1, y: 1, label: 'Chiamaka Okonkwo' });
  engage.error(new Error('boom'));
  await engage.flush(true);
  const all = JSON.stringify(sent);
  for (const name of NAMES) assert.ok(!all.includes(name), `${name} left the device: ${all}`);
  assert.ok(change.kind === 'error' && !change.message.includes('Okonkwo'), 'the message kept with a replay frame is masked too');
  const changed = sent.find((e) => e.name === 'screen.changed');
  assert.equal(changed.props.buttons, 'Send to •••••••• ••••••• | Send Money');
});

test('the web reader leaves table cells, list rows and paragraphs on the page', () => {
  const doc = parseHTML(`<!doctype html><html><head><title>Accounts</title></head><body>
    <h1>Your customers</h1><h2>Recent activity</h2>
    <p>Paragraph about Ngozi</p><blockquote>Quoted Ngozi</blockquote>
    <ul><li>Row for Ngozi<h3>Heading of Ngozi</h3></li></ul>
    <table><caption>x</caption><tr><th>Name</th></tr><tr><td>Cell Ngozi<h2>Ngozi inside a cell</h2></td></tr></table>
    <dl><dt>Account holder</dt><dd>Ngozi Eze</dd></dl>
    <figure><figcaption>Photo of Ngozi</figcaption></figure>
    <div role="row"><h3>Ngozi grid row</h3></div><div role="listitem"><h3>Ngozi list item</h3></div>
    <button>Export</button>
  </body></html>`).document as unknown as Document;
  for (const el of Array.from(doc.querySelectorAll('*'))) Object.assign(el, { getBoundingClientRect: undefined });
  const page = readPage(doc);
  assert.ok(!JSON.stringify(page.texts).includes('Ngozi'), JSON.stringify(page.texts));
  assert.deepEqual(page.texts, ['Recent activity', 'Account holder']);
  assert.equal(page.title, 'Your customers');
  assert.deepEqual(page.buttons, ['Export']);
  assert.ok((page.listItems ?? 0) >= 2, 'rows are still counted');
});

const pageOf = (body: string) => {
  const doc = parseHTML(`<!doctype html><html><head><title>Accounts</title></head><body>${body}</body></html>`).document as unknown as Document;
  for (const el of Array.from(doc.querySelectorAll('*'))) Object.assign(el, { getBoundingClientRect: undefined });
  return doc;
};

test('the web reader never takes typed values, picked options or sensitive parts as words', () => {
  const doc = pageOf(`
    <button>Pay <span data-engage-sensitive>Ngozi</span></button>
    <label>Recipient <select><option>Ngozi</option></select></label>
    <label>Note <textarea>Ngozi owes me</textarea></label>
    <div role="button"><span contenteditable="true">Ngozi</span>Edit</div>
    <h2>Hello <span data-engage-sensitive>Ngozi</span></h2>
    <input aria-invalid="true" aria-describedby="hint"><p id="hint" data-engage-sensitive>Ngozi</p>`);
  const input = doc.querySelector('input') as unknown as { value: string; validationMessage: string };
  Object.defineProperty(input, 'value', { value: 'ngozi' });
  Object.defineProperty(input, 'validationMessage', { value: "'ngozi' is missing an '@'." });
  const page = readPage(doc);
  assert.ok(!/ngozi/i.test(JSON.stringify(page)), JSON.stringify(page));
  assert.deepEqual(page.buttons, ['Pay', 'Edit']);
});

test('the web reader leaves links and buttons that stand for a record, and keeps navigation', () => {
  const page = readPage(pageOf(`
    <nav><ul><li><a href="#">Home</a></li></ul></nav>
    <ul><li><a href="#">Ngozi</a></li></ul>
    <table><tr><td><button>Ngozi</button></td></tr></table>
    <a href="#"><p>Ngozi</p></a>
    <p>Paid to <a href="#">Ngozi</a></p>
    <p><button>Continue</button></p>`));
  assert.deepEqual(page.buttons, ['Home', 'Continue']);
});

test('emails and long numbers in a path do not become screen names', () => {
  assert.equal(pathScreen('/users/ngozi%40example.com/cards'), '/users/:id/cards');
  assert.equal(pathScreen('/customers/08012345678'), '/customers/:id');
  assert.equal(pathScreen('/orders/123'), '/orders/123');
  assert.equal(pathScreen(''), '/');
});

test('names in an error message do not leave with the crash report', () => {
  const report = errorReport(new Error('No wallet for Chiamaka Okonkwo'), false, null, 'app');
  assert.ok(!report.message.includes('Okonkwo'), report.message);
});
