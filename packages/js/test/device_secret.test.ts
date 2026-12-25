import test from 'node:test';
import assert from 'node:assert/strict';
import { FtEngage, FtEngageChat, MemoryStorage, deviceSecret } from '../src/index.ts';

const SECRET = /^[0-9a-f]{64}$/;

const recorder = () => {
  const seen: Array<{ path: string; secret: string | undefined }> = [];
  const fetch = async (url: string, init: { headers: Record<string, string> }) => {
    seen.push({ path: new URL(url).pathname, secret: init.headers['x-engage-device-secret'] });
    return { status: 200, text: async () => '{}', json: async () => ({}) };
  };
  return { seen, fetch };
};

test('one device keeps one secret and sends it with its requests', async () => {
  const storage = new MemoryStorage();
  const { seen, fetch } = recorder();
  const config = { publicKey: 'pk_test_abc', endpoint: 'https://api.example.com', platform: 'web' as const, storage, flushIntervalMs: null, fetch };
  const engage = await FtEngage.init(config);
  await engage.supportChat();
  const kept = await deviceSecret(storage);
  assert.match(kept, SECRET);
  assert.equal(seen.find((c) => c.path === '/v1/support/chat')?.secret, kept);
  await FtEngage.init(config);
  assert.equal(await deviceSecret(storage), kept);
});

test('a chat given someone else’s install id store does not invent a secret for it', async () => {
  const { seen, fetch } = recorder();
  await FtEngageChat.start({ chatKey: 'ck_test_abc', endpoint: 'https://api.example.com', installId: 'inst_given', fetch: fetch as never });
  await new Promise((r) => setTimeout(r, 10));
  assert.equal(seen.find((c) => c.path === '/v1/chat/session')?.secret, undefined);
  await FtEngageChat.start({ chatKey: 'ck_test_abc', endpoint: 'https://api.example.com', fetch: fetch as never });
  await new Promise((r) => setTimeout(r, 10));
  assert.match(seen.filter((c) => c.path === '/v1/chat/session').at(-1)!.secret!, SECRET);
});
