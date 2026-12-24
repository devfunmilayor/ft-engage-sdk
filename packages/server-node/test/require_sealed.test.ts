import test from 'node:test';
import assert from 'node:assert/strict';
import { createCipheriv, createDecipheriv, createECDH, hkdfSync } from 'node:crypto';
import { FtEngageServer } from '../src/index.ts';

const LABEL = 'ft-engage-envelope-v1';
const server = createECDH('prime256v1');
server.generateKeys();
const derive = (secret: Buffer, direction: string) => Buffer.from(hkdfSync('sha256', secret, Buffer.from(LABEL), Buffer.from(`k1|${direction}`), 32));

/** Opens a sealed call as the server does and seals the answer to it. */
const answer = (body: string, reply: unknown) => {
  const e = JSON.parse(body) as { epk: string; iv: string; ct: string };
  const secret = server.computeSecret(Buffer.from(e.epk, 'base64'));
  const raw = Buffer.from(e.ct, 'base64');
  const d = createDecipheriv('aes-256-gcm', derive(secret, 'req'), Buffer.from(e.iv, 'base64'));
  d.setAAD(Buffer.from(`${LABEL}|req|k1|${e.epk}`));
  d.setAuthTag(raw.subarray(raw.length - 16));
  const clear = Buffer.concat([d.update(raw.subarray(0, raw.length - 16)), d.final()]);
  const call = JSON.parse(clear.subarray(4, 4 + clear.readUInt32BE(0)).toString()) as { n: string };
  const json = Buffer.from(JSON.stringify(reply));
  const out = Buffer.alloc(json.length + 4);
  out.writeUInt32BE(json.length, 0);
  json.copy(out, 4);
  const iv = Buffer.alloc(12, 1);
  const c = createCipheriv('aes-256-gcm', derive(secret, 'res'), iv);
  c.setAAD(Buffer.from(`${LABEL}|res|k1|${e.epk}|${call.n}`));
  return JSON.stringify({ iv: iv.toString('base64'), ct: Buffer.concat([c.update(out), c.final(), c.getAuthTag()]).toString('base64') });
};

type Reply = [number, string] | 'sealed';

const make = (config: { requireSealed?: boolean; encrypt?: boolean }, replies: Reply[], keyStatus = 200) => {
  const calls: string[] = [];
  const fetch = async (url: string, init: { method: string; headers: Record<string, string>; body?: string }) => {
    calls.push(`${init.method} ${url.replace('https://api.example.com', '')}`);
    if (url.endsWith('/v1/envelope/key')) return { status: keyStatus, text: async () => JSON.stringify({ kid: 'k1', publicKey: server.getPublicKey().toString('base64') }) };
    const reply = replies.length > 1 ? replies.shift()! : replies[0]!;
    const [status, text] = reply === 'sealed' ? [200, answer(init.body!, { s: 200, b: { ok: true } })] : reply;
    return { status, text: async () => text };
  };
  const client = new FtEngageServer({ secretKey: 'sk_test_abc', endpoint: 'https://api.example.com', fetch, sleep: async () => {}, ...config });
  return { client, calls };
};

const unsealed: Array<[number, string]> = [[200, '{"ok":true}'], [200, '<html>sign in</html>'], [200, ''], [200, 'null'], [200, '{"ct":"AAAA"}'], [400, '{"error":"invalid_identify"}'], [404, '{"error":"not_found"}'], [429, '{"error":"rate_limited"}'], [502, '<html>bad gateway</html>']];

test('with requireSealed every unsealed reply is refused, whatever its status', async () => {
  for (const reply of unsealed) {
    const { client, calls } = make({ requireSealed: true }, [reply]);
    await assert.rejects(client.request('POST', '/v1/identify', {}), /^Error: unsealed_reply$/, JSON.stringify(reply));
    assert.equal(calls.filter((c) => c === 'POST /v1/x').length, 3);
  }
});

test('requireSealed overrides encrypt: false and a custom fetch, and accepts a sealed reply', async () => {
  const { client, calls } = make({ requireSealed: true, encrypt: false }, ['sealed']);
  assert.deepEqual(await client.request('POST', '/v1/identify', {}), { ok: true });
  assert.deepEqual(calls, ['GET /v1/envelope/key', 'POST /v1/x']);
});

test('with requireSealed a server without a key fails the call and nothing goes plain', async () => {
  const { client, calls } = make({ requireSealed: true }, ['sealed'], 404);
  await assert.rejects(client.request('POST', '/v1/identify', {}), /envelope_required/);
  assert.ok(calls.every((c) => c === 'GET /v1/envelope/key'));
});

test('with requireSealed a stale key is fetched again once, and the retry must be sealed', async () => {
  const { client, calls } = make({ requireSealed: true }, [[400, '{"error":"stale_request"}'], 'sealed']);
  assert.deepEqual(await client.request('POST', '/v1/identify', {}), { ok: true });
  assert.equal(calls.length, 4);
});

test('without requireSealed nothing changes: a custom fetch is plain and unsealed answers pass', async () => {
  const plain = make({}, [[200, '{"ok":true}']]);
  assert.deepEqual(await plain.client.request('POST', '/v1/identify', {}), { ok: true });
  assert.deepEqual(plain.calls, ['POST /v1/identify']);
  const sealing = make({ encrypt: true }, [[200, '{"ok":true}']]);
  assert.deepEqual(await sealing.client.request('POST', '/v1/identify', {}), { ok: true });
});
