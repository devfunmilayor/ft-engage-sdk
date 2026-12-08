import test from 'node:test';
import assert from 'node:assert/strict';
import { LiveLink, watchSupportChat } from '../src/index.ts';

const fakeSocket = () => {
  const sent: any[] = [];
  let closed = false;
  const socket = {
    onopen: null as null | (() => void),
    onmessage: null as null | ((e: { data: unknown }) => void),
    onclose: null as null | (() => void),
    send: (d: string) => {
      const m = JSON.parse(d);
      sent.push(m);
      if (m.type === 'connection_init') queueMicrotask(() => socket.onmessage!({ data: JSON.stringify({ type: 'connection_ack' }) }));
    },
    close: () => (closed = true),
  };
  return { socket, sent, closed: () => closed, serve: (m: unknown) => socket.onmessage!({ data: JSON.stringify(m) }) };
};

test('one socket carries call signals both ways, and closes when nothing is left', async () => {
  const f = fakeSocket();
  const link = new LiveLink('wss://live.test/v1/graphql/ws', 'pk_test_abc', 'inst_1', () => f.socket as never);
  const got: unknown[] = [];
  const stop = link.subscribe('subscription { callSignals(callId: "k1") { kind data } }', { c: 'k1' }, (d) => got.push(d));
  f.socket.onopen!();
  await new Promise((r) => setTimeout(r, 0));
  assert.deepEqual(f.sent[0].payload, { authorization: 'Bearer pk_test_abc', installId: 'inst_1' });
  const subId = f.sent[1].id;
  const sending = link.request('mutation { sendCallSignal(callId: "k1", kind: "offer", data: "{}") }', {});
  await new Promise((r) => setTimeout(r, 0));
  const reqId = f.sent[2].id;
  f.serve({ id: reqId, type: 'next', payload: { data: { sendCallSignal: true } } });
  assert.deepEqual(await sending, { sendCallSignal: true });
  f.serve({ id: subId, type: 'next', payload: { data: { callSignals: { kind: 'answer', data: '{}' } } } });
  assert.deepEqual(got, [{ callSignals: { kind: 'answer', data: '{}' } }]);
  assert.equal(f.closed(), false, 'still listening');
  stop();
  assert.equal(f.closed(), true);
});

test('the live chat reports a ringing call from the agent', () => {
  const f = fakeSocket();
  const pushes: any[] = [];
  watchSupportChat('wss://live.test', 'pk_test_abc', 'inst_1', (c) => pushes.push(c), () => f.socket as never);
  f.socket.onopen!();
  f.serve({ type: 'connection_ack' });
  f.serve({ id: '1', type: 'next', payload: { data: { myChat: { id: 'c1', status: 'assigned', messages: [], call: { id: 'k9', status: 'ringing', startedBy: 'agent' } } } } });
  assert.deepEqual(pushes[0].call, { id: 'k9', status: 'ringing', startedBy: 'agent' });
});
