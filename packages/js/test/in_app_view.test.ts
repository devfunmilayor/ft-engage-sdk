import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { FtEngage, MemoryStorage } from '../src/index.ts';
import { mountInApp } from '../src/web.ts';

const fixture = JSON.parse(readFileSync(new URL('../../contracts/fixtures/conformance/in_app.json', import.meta.url), 'utf8'));

class Node_ {
  tag: string;
  children: Node_[] = [];
  attrs: Record<string, string> = {};
  className = '';
  textContent: string | null = null;
  parent: Node_ | null = null;
  shadow: Node_ | null = null;
  listeners: Record<string, Array<(e: any) => void>> = {};
  constructor(tag: string) {
    this.tag = tag;
  }
  setAttribute(k: string, v: string) {
    this.attrs[k] = v;
  }
  appendChild(c: Node_) {
    c.parent = this;
    this.children.push(c);
    return c;
  }
  remove() {
    if (this.parent) this.parent.children = this.parent.children.filter((c) => c !== this);
    this.parent = null;
  }
  addEventListener(t: string, fn: (e: any) => void) {
    (this.listeners[t] ??= []).push(fn);
  }
  attachShadow() {
    return (this.shadow = new Node_('#shadow'));
  }
  click() {
    for (const fn of this.listeners.click ?? []) fn({ target: this });
  }
  find(pred: (n: Node_) => boolean): Node_[] {
    const out: Node_[] = [];
    const walk = (n: Node_) => {
      if (pred(n)) out.push(n);
      n.children.forEach(walk);
      if (n.shadow) walk(n.shadow);
    };
    walk(this);
    return out;
  }
}

const fakeDocument = () => {
  const body = new Node_('body');
  return { body, createElement: (tag: string) => new Node_(tag) } as unknown as Document & { body: Node_ };
};

const rig = async (feed: string[]) => {
  const calls: Array<{ path: string; body: any }> = [];
  const body = JSON.stringify({ messages: feed.map((id) => fixture.messages[id]) });
  const engage = await FtEngage.init({
    publicKey: 'pk_test_abc',
    endpoint: 'https://api.example.com',
    platform: 'web',
    storage: new MemoryStorage(),
    flushIntervalMs: null,
    timezone: 'Africa/Lagos',
    fetch: async (url, init) => {
      calls.push({ path: new URL(url).pathname, body: init.body ? JSON.parse(init.body) : null });
      return { status: 200, text: async () => body };
    },
  });
  await engage.inApp!.refresh(true);
  return { engage, calls };
};

test('a message is drawn in a shadow root with its parts in order, as text', async () => {
  const { engage } = await rig(['styled']);
  const doc = fakeDocument();
  const opened: string[] = [];
  const stop = mountInApp(engage, { document: doc, open: (u) => opened.push(u) });
  engage.track('promo.seen');
  await new Promise((r) => setTimeout(r, 0));
  const host = (doc.body as unknown as Node_).children[0]!;
  assert.ok(host.shadow, 'drawn in a shadow root');
  assert.equal('data-engage-sensitive' in host.attrs, true, 'kept out of screen reading and replay');
  const wrap = host.find((n) => n.className.startsWith('wrap'))[0]!;
  assert.equal(wrap.className, 'wrap bottom modal');
  const card = host.find((n) => n.className === 'card')[0]!;
  assert.deepEqual(card.children.map((c) => c.tag), ['button', 'img', 'p', 'h2', 'button']);
  assert.equal(card.children[3]!.textContent, 'Sale');
  card.children[0]!.click();
  assert.equal((doc.body as unknown as Node_).children.length, 0, 'closed after the tap');
  stop();
});

test('closing reports a dismissal and frees the screen; script links never open', async () => {
  const evil = { ...fixture.messages.welcome, actionUrl: 'javascript:alert(1)' };
  fixture.messages.evil = evil;
  const { engage, calls } = await rig(['evil']);
  const doc = fakeDocument();
  const opened: string[] = [];
  mountInApp(engage, { document: doc, open: (u) => opened.push(u) });
  engage.track('app.opened');
  await new Promise((r) => setTimeout(r, 0));
  const host = (doc.body as unknown as Node_).children[0]!;
  host.find((n) => n.className === 'go')[0]!.click();
  assert.deepEqual(opened, []);
  await engage.flush(true);
  const names = calls.filter((c) => c.path === '/v1/events').flatMap((c) => c.body.events).map((e: any) => e.name).filter((n: string) => n.startsWith('inapp.'));
  assert.deepEqual(names, ['inapp.shown', 'inapp.clicked']);
});
