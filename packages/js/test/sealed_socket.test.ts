import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fromBase64, openStreamSession } from '../src/envelope.ts';
import { sealedSocket } from '../src/sealed_socket.ts';
import type { Socket } from '../src/live_link.ts';

const v = JSON.parse(readFileSync(new URL('./fixtures/envelope_vector.json', import.meta.url), 'utf8'));
const key = { kid: v.kid as string, publicKey: fromBase64(v.serverPublicKey) };
const vec = v.stream as { hello: unknown; up: Array<{ plain: string; frame: string }>; down: Array<{ plain: string; frame: string }> };

class Fake implements Socket {
  sent: string[] = [];
  closed = false;
  onopen: (() => void) | null = null;
  onmessage: ((e: { data: unknown }) => void) | null = null;
  onclose: (() => void) | null = null;
  send(data: string) {
    this.sent.push(data);
  }
  close() {
    this.closed = true;
  }
}

test('the SDK seals socket frames to exactly the bytes the server code makes and opens its frames', () => {
  const s = openStreamSession(key, { privateKey: fromBase64(v.ephemeralPrivate) });
  assert.deepEqual(s.hello, vec.hello);
  for (const f of vec.up) assert.equal(s.seal(f.plain), f.frame);
  for (const f of vec.down) assert.equal(s.open(f.frame), f.plain);
});

test('a socket says hello, then everything it sends and receives is sealed', async () => {
  const inner = new Fake();
  const out = sealedSocket(inner, async () => key, (n) => new Uint8Array(n).fill(5));
  const opened: string[] = [];
  const got: unknown[] = [];
  out.onopen = () => opened.push('open');
  out.onmessage = (e) => got.push(e.data);
  inner.onopen!();
  await new Promise((r) => setTimeout(r, 10));
  assert.equal(JSON.parse(inner.sent[0]!).t, 'hello');
  assert.deepEqual(opened, [], 'not open until the server is ready');
  inner.onmessage!({ data: '{"t":"ready"}' });
  assert.deepEqual(opened, ['open']);
  out.send('{"type":"connection_init"}');
  assert.ok(!inner.sent[1]!.includes('connection_init'), 'nothing readable goes out');
});

test('a server with no key leaves the socket plain, and a key that cannot be fetched closes it', async () => {
  const plain = new Fake();
  const out = sealedSocket(plain, async () => null);
  const opened: string[] = [];
  out.onopen = () => opened.push('open');
  plain.onopen!();
  await new Promise((r) => setTimeout(r, 10));
  assert.deepEqual(opened, ['open']);
  out.send('hi');
  assert.deepEqual(plain.sent, ['hi']);
  const down = new Fake();
  sealedSocket(down, async () => {
    throw new Error('down');
  });
  down.onopen!();
  await new Promise((r) => setTimeout(r, 10));
  assert.equal(down.closed, true);
});
