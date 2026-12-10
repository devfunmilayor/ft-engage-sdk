import test from 'node:test';
import assert from 'node:assert/strict';
import { FtEngage, MemoryStorage } from '@ft-engage/sdk';
import type { EngageAction, InAppMessage } from '@ft-engage/sdk';
import { bind } from '../src/bind.ts';
import { inAppController } from '../src/in_app_controller.ts';
import type { CustomInApp } from '../src/in_app_controller.ts';

const tick = () => new Promise((r) => setTimeout(r, 0));

const gold = {
  layout: 'modal',
  pages: [
    {
      blocks: [
        { type: 'heading', text: 'Meet Gold' },
        { type: 'button', label: 'Get it', style: 'primary', actions: [{ type: 'track', event: 'gold.tapped', value: 'hero' }, { type: 'openScreen', route: '/cards/:id', params: { id: 'gold' } }, { type: 'close' }] },
        { type: 'button', label: 'Later', style: 'text', actions: [{ type: 'close' }] },
        { type: 'button', label: 'Next', style: 'secondary', actions: [{ type: 'page', page: 1 }] },
      ],
    },
    { blocks: [{ type: 'code', code: 'GOLD25', label: 'Use code' }, { type: 'rating', kind: 'stars', event: 'nps.rated' }] },
  ],
};

const rig = async (messages: unknown[]) => {
  const sent: Array<{ path: string; body: any }> = [];
  const feed = JSON.stringify({ messages });
  const engage = await FtEngage.init({
    publicKey: 'pk_test_rn',
    endpoint: 'https://api.example.com',
    platform: 'android',
    storage: new MemoryStorage(),
    flushIntervalMs: null,
    timezone: 'Africa/Lagos',
    fetch: async (url, init) => (sent.push({ path: new URL(url).pathname, body: init.body ? JSON.parse(init.body) : null }), { status: 200, text: async () => feed }),
  });
  await engage.inApp!.refresh(true);
  const names = async () => {
    await engage.flush(true);
    return sent.filter((s) => s.path === '/v1/events').flatMap((s) => s.body.events).filter((e: any) => /^(inapp\.|nps\.|gold\.)/.test(e.name)).map((e: any) => [e.name, e.props]);
  };
  return { engage, sent, names };
};

const message = (extra: Record<string, unknown> = {}) => ({ id: 'm', trigger: { event: 'promo.seen' }, layout: 'modal', title: 'T', body: 'B', delaySeconds: 0, maxShows: 5, minHoursBetween: 0, design: gold, ...extra });

const show = async (engage: FtEngage, controller: ReturnType<typeof inAppController>) => {
  let current: InAppMessage | null = null;
  const stop = controller.watch((m) => (current = m));
  engage.track('promo.seen');
  await tick();
  return { current: () => current!, shown: () => current, stop };
};

test('a button runs its actions in order: the SDK tracks and opens links, the app takes the screen, the close action closes; one tap is reported', async () => {
  const { engage, names } = await rig([message()]);
  const opened: string[] = [];
  const handled: EngageAction[] = [];
  const controller = inAppController(engage, (u) => opened.push(u), { onAction: (a) => (handled.push(a), a.type === 'openScreen') });
  const view = await show(engage, controller);
  const m = view.current();
  assert.equal(m.design!.pages.length, 2);
  const button = m.design!.pages[0]!.blocks[1] as { label: string; actions: EngageAction[] };
  await controller.press(m, [{ type: 'openUrl', url: 'https://example.com/gold' }], 'Link', { page: () => undefined });
  assert.deepEqual(opened, ['https://example.com/gold'], 'a link the app did not handle opens');
  assert.equal(view.shown(), m, 'a link alone does not close the message');
  await controller.press(m, button.actions, button.label, { page: () => undefined });
  assert.equal(view.shown(), null, 'closed by the close action');
  assert.deepEqual(handled.map((a) => a.type), ['openUrl', 'openScreen']);
  const reported = await names();
  assert.deepEqual(reported.map(([n]: any[]) => n), ['inapp.shown', 'inapp.clicked', 'gold.tapped']);
  assert.equal(reported[1]![1].button, 'Link', 'the first tap is the one reported');
  assert.equal(reported[2]![1].value, 'hero');
  assert.equal(reported.some(([n]: any[]) => n === 'inapp.dismissed'), false, 'a tap is not also a dismissal');
  view.stop();
});

test('closing without a tap reports a dismissal; a button that only closes or turns a page is not a tap', async () => {
  const { engage, names } = await rig([message()]);
  const controller = inAppController(engage, () => undefined);
  const view = await show(engage, controller);
  const m = view.current();
  const pages: number[] = [];
  const blocks = m.design!.pages[0]!.blocks as Array<{ label?: string; actions?: EngageAction[] }>;
  await controller.press(m, blocks[3]!.actions!, 'Next', { page: (n) => pages.push(n) });
  assert.deepEqual(pages, [1]);
  assert.equal(view.shown(), m, 'turning the page leaves the message up');
  await controller.press(m, blocks[2]!.actions!, 'Later', { page: () => undefined });
  assert.equal(view.shown(), null);
  assert.deepEqual((await names()).map(([n]: any[]) => n), ['inapp.shown', 'inapp.dismissed']);
  view.stop();
});

test('the close button dismisses; copying a code is not a tap and goes to onCopy; ratings send their event with the value', async () => {
  const { engage, names } = await rig([message()]);
  const copied: string[] = [];
  const controller = inAppController(engage, () => undefined, { onCopy: (t) => void copied.push(t) });
  const view = await show(engage, controller);
  const m = view.current();
  await controller.copy(m, 'GOLD25', { page: () => undefined });
  controller.rate(m, 'nps.rated', 4);
  assert.deepEqual(copied, ['GOLD25']);
  controller.dismiss(m);
  assert.equal(view.shown(), null);
  const reported = await names();
  assert.deepEqual(reported.map(([n]: any[]) => n), ['inapp.shown', 'nps.rated', 'inapp.dismissed']);
  assert.deepEqual(reported[1]![1], { message: 'm', value: '4' });
  view.stop();

  const asked: EngageAction[] = [];
  const noClipboard = inAppController(engage, () => undefined, { onAction: (a) => (asked.push(a), true) });
  await noClipboard.copy(m, 'GOLD25', { page: () => undefined });
  assert.deepEqual(asked, [{ type: 'copy', value: 'GOLD25' }], 'without onCopy the app is asked');
});

test('a custom design goes to the app, which reports one tap and the close', async () => {
  const custom = { layout: 'custom', pages: [{ blocks: [{ type: 'heading', text: 'Fallback' }] }], custom: { kind: 'survey' } };
  const { engage, names } = await rig([message({ design: custom })]);
  const controller = inAppController(engage, () => undefined);
  const view = await show(engage, controller);
  let info: CustomInApp | null = null;
  controller.custom(view.current(), (i) => (info = i));
  assert.deepEqual(info!.custom, { kind: 'survey' });
  info!.tap('Answer');
  info!.tap('Again');
  info!.close();
  info!.close();
  assert.equal(view.shown(), null);
  assert.deepEqual((await names()).map(([n, p]: any[]) => [n, p.button ?? null]), [['inapp.shown', null], ['inapp.clicked', 'Answer']]);
  view.stop();
});

test('a plain card still works and sends its link through onAction', async () => {
  const welcome = { id: 'w', trigger: { event: 'promo.seen' }, layout: 'banner', title: 'Hi', body: 'Welcome', buttonLabel: 'Go', actionUrl: 'myapp://home', delaySeconds: 0, maxShows: 3, minHoursBetween: 0 };
  const { engage } = await rig([welcome]);
  const asked: EngageAction[] = [];
  const controller = inAppController(engage, () => undefined, { onAction: (a) => (asked.push(a), true) });
  const view = await show(engage, controller);
  controller.act(view.current(), 'clicked', () => undefined);
  await tick();
  assert.deepEqual(asked, [{ type: 'deepLink', url: 'myapp://home' }]);
  view.stop();
});

const fakes = () => {
  const store = new Map<string, string>();
  const listeners: Record<string, (v: any) => void> = {};
  const sent: Array<{ path: string; body: any }> = [];
  return {
    sent,
    listeners,
    deps: {
      os: 'ios',
      appState: { addEventListener: (_: 'change', fn: (s: string) => void) => ((listeners.app = fn), { remove: () => delete listeners.app }) },
      linking: { getInitialURL: async () => null, addEventListener: () => ({ remove: () => undefined }) },
      asyncStorage: {
        getItem: async (k: string) => store.get(k) ?? null,
        setItem: async (k: string, v: string) => void store.set(k, v),
        removeItem: async (k: string) => void store.delete(k),
      },
    },
    fetch: async (url: string, init: { body?: string }) => {
      sent.push({ path: new URL(url).pathname, body: JSON.parse(init.body ?? '{}') });
      return { status: 200 };
    },
  };
};

test('coming back to the foreground reports app.opened (once, after being away), and the screens are registered at start', async () => {
  const f = fakes();
  const { engage, stop } = await bind(
    { publicKey: 'pk_test_rn', endpoint: 'https://api.example.com', flushIntervalMs: null, fetch: f.fetch, links: false, screens: [{ route: '/cards', name: 'Cards' }, { route: '/transfer/:id', name: 'Transfer' }] },
    f.deps,
  );
  await tick();
  const routes = f.sent.filter((s) => s.path === '/v1/app/routes');
  assert.equal(routes.length, 1);
  assert.deepEqual(routes[0]!.body.routes, [{ route: '/cards', name: 'Cards' }, { route: '/transfer/:id', name: 'Transfer' }]);
  engage.screen('Home');
  f.listeners.app!('active');
  f.listeners.app!('background');
  f.listeners.app!('active');
  f.listeners.app!('active');
  await engage.flush(true);
  const opened = f.sent.filter((s) => s.path === '/v1/events').flatMap((s) => s.body.events).filter((e: { name: string }) => e.name === 'app.opened');
  assert.equal(opened.length, 1, 'the session start reported one, and the same-second return adds no duplicate');
  stop();
});
