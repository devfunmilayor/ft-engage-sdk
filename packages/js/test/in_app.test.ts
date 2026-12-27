import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { FtEngage, InAppEngine, MemoryStorage, parseInApp } from '../src/index.ts';
import type { InAppMessage } from '../src/index.ts';

const fixture = JSON.parse(readFileSync(new URL('../../contracts/fixtures/conformance/in_app.json', import.meta.url), 'utf8'));
const tick = () => new Promise((r) => setTimeout(r, 0));

for (const c of fixture.cases) {
  test(`conformance: ${c.name}`, async () => {
    let now = Date.parse(fixture.start);
    const body = JSON.stringify({ messages: c.feed.map((id: string) => fixture.messages[id]) });
    const tracked: string[] = [];
    const engine = new InAppEngine({ storage: new MemoryStorage(), now: () => new Date(now), track: (name, props) => tracked.push(`${name}:${props.message}`), fetch: async () => body });
    const seen: string[] = [];
    engine.subscribe((m) => seen.push(m.id));
    const byId = new Map<string, InAppMessage>();
    for (const step of c.steps) {
      if ('refresh' in step) {
        const before = seen.length;
        await engine.refresh(true);
        await tick();
        for (const m of engine.messages) byId.set(m.id, m);
        assert.equal(seen.length > before ? seen.at(-1) : null, step.expect, 'refresh');
      } else if ('event' in step) {
        const before = seen.length;
        const heldBefore = tracked.filter((t) => t.startsWith('inapp.held:')).length;
        engine.onEvent(step.event, step.screen ?? null);
        await tick();
        assert.equal(seen.length > before ? seen.at(-1) : null, step.expect, `${step.event} ${step.screen ?? ''}`);
        const held = tracked.filter((t) => t.startsWith('inapp.held:')).slice(heldBefore);
        assert.deepEqual(held, step.reportedHeld ? [`inapp.held:${step.reportedHeld}`] : [], 'held reports');
      } else if ('shown' in step) await engine.shown(byId.get(step.shown)!);
      else if ('clicked' in step) engine.clicked(byId.get(step.clicked)!);
      else if ('dismissed' in step) engine.dismissed(byId.get(step.dismissed)!);
      else if ('advanceHours' in step) now += step.advanceHours * 3_600_000;
    }
  });
}

test('conformance: layouts', () => {
  for (const [id, want] of Object.entries<any>(fixture.layouts)) {
    const m = parseInApp(fixture.messages[id])!;
    assert.equal(m.position, want.position, id);
    assert.deepEqual(m.parts, want.parts, id);
    if (want.designPages !== undefined) assert.equal(m.design?.pages.length, want.designPages, `${id} design pages`);
  }
  assert.equal(parseInApp(fixture.messages.broken), null);
});

test('the client fetches the feed, reports reactions and refreshes after an issue', async () => {
  const calls: Array<{ method: string; path: string; body: any }> = [];
  const feed = JSON.stringify({ messages: [fixture.messages.welcome] });
  const engage = await FtEngage.init({
    publicKey: 'pk_test_abc',
    endpoint: 'https://api.example.com',
    platform: 'web',
    storage: new MemoryStorage(),
    flushIntervalMs: null,
    timezone: 'Africa/Lagos',
    fetch: async (url, init) => {
      calls.push({ method: init.method, path: new URL(url).pathname + new URL(url).search, body: init.body ? JSON.parse(init.body) : null });
      return { status: 200, text: async () => feed };
    },
  });
  await tick();
  assert.ok(calls.some((c) => c.method === 'GET' && c.path === `/v1/in-app?installId=${engage.id}&opens=1`));
  const offered: InAppMessage[] = [];
  engage.inApp!.subscribe((m) => offered.push(m));
  engage.track('app.opened');
  await tick();
  assert.equal(offered[0]?.id, 'welcome');
  await engage.inApp!.shown(offered[0]!);
  engage.inApp!.clicked(offered[0]!);
  await engage.flush(true);
  const names = calls.filter((c) => c.path === '/v1/events').flatMap((c) => c.body.events).map((e: any) => [e.name, e.props.message]).filter(([n]: any[]) => String(n).startsWith('inapp.'));
  assert.deepEqual(names, [['inapp.shown', 'welcome'], ['inapp.clicked', 'welcome']]);
  const gets = calls.filter((c) => c.method === 'GET').length;
  await engage.reportIssue('sign_in_failed');
  assert.equal(calls.filter((c) => c.method === 'GET').length, gets + 1);
});
