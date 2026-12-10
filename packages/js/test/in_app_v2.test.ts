import test, { afterEach } from 'node:test';
import assert from 'node:assert/strict';
import { readdirSync, readFileSync } from 'node:fs';
import { parseHTML } from 'linkedom';
import { FtEngage, InAppEngine, MemoryStorage, fillRoute, parseAction, parseDesign, parseInApp, runActions, safeUrl } from '../src/index.ts';
import type { ActionEnv, EngageAction } from '../src/index.ts';
import { mountInApp as mountPlain } from '../src/web.ts';
import type { MountInAppOptions } from '../src/web.ts';

const stops: Array<() => void> = [];
const mountInApp = (engage: FtEngage, options: MountInAppOptions) => {
  const stop = mountPlain(engage, options);
  stops.push(stop);
  return stop;
};
afterEach(() => {
  for (const stop of stops.splice(0)) stop();
});

const fixtureDir = (kind: string) => new URL(`../../contracts/fixtures/${kind}/`, import.meta.url);
const designs = (kind: 'valid' | 'invalid') =>
  readdirSync(fixtureDir(kind))
    .filter((f) => f.startsWith('inappdesign_'))
    .map((f) => ({ file: f, design: JSON.parse(readFileSync(new URL(f, fixtureDir(kind)), 'utf8')) }));
const tick = (ms = 0) => new Promise((r) => setTimeout(r, ms));

const message = (id: string, design: unknown, extra: Record<string, unknown> = {}) => ({
  id,
  trigger: { event: 'promo.seen' },
  layout: 'modal',
  title: 'Plain title',
  body: 'Plain body',
  delaySeconds: 0,
  maxShows: 5,
  minHoursBetween: 0,
  design,
  ...extra,
});

const rig = async (messages: unknown[]) => {
  const calls: Array<{ method: string; path: string; body: any }> = [];
  const feed = JSON.stringify({ messages });
  const engage = await FtEngage.init({
    publicKey: 'pk_test_v2',
    endpoint: 'https://api.example.com',
    platform: 'web',
    storage: new MemoryStorage(),
    flushIntervalMs: null,
    timezone: 'Africa/Lagos',
    fetch: async (url, init) => {
      const u = new URL(url);
      calls.push({ method: init.method, path: u.pathname, body: init.body ? JSON.parse(init.body) : null });
      return { status: 200, text: async () => feed };
    },
  });
  await engage.inApp!.refresh(true);
  const names = async () => {
    await engage.flush(true);
    return calls
      .filter((c) => c.path === '/v1/events')
      .flatMap((c) => c.body.events)
      .filter((e: any) => /^(inapp\.|nps\.|gold\.)/.test(e.name))
      .map((e: any) => [e.name, e.props]);
  };
  return { engage, calls, names };
};

const dom = () => parseHTML('<html><body></body></html>').document as unknown as Document;
const shadowOf = (doc: Document) => {
  const host = doc.body.children[0] as unknown as { shadowRoot: ParentNode } | undefined;
  return host?.shadowRoot ?? null;
};
const press = (el: Element | null | undefined) => (el as unknown as { click(): void }).click();
const buttons = (root: ParentNode, label: string) => Array.from(root.querySelectorAll('button')).filter((b) => b.textContent === label);
const key = (doc: Document, k: string, extra: Record<string, unknown> = {}) => {
  const e: any = new (doc.defaultView as any).Event('keydown', { cancelable: true });
  e.key = k;
  Object.assign(e, extra);
  doc.dispatchEvent(e);
  return e;
};

test('designs from the contract fixtures parse; unsafe or unknown parts are dropped on the device', () => {
  for (const { file, design } of designs('valid')) {
    const d = parseDesign(design);
    assert.ok(d, `${file} parses`);
    assert.ok(d.pages.length >= 1 && d.pages.length <= 5, file);
  }
  const by = Object.fromEntries(designs('invalid').map((x) => [x.file, x.design]));
  for (const f of ['unknown_action', 'unknown_block', 'no_pages', 'http_image', 'button_no_actions', 'route_not_absolute']) {
    assert.equal(parseDesign(by[`inappdesign_${f}.json`]), null, `${f} leaves nothing to draw`);
  }
  assert.equal(parseDesign(by['inappdesign_six_pages.json'])!.pages.length, 5, 'at most five pages');
  assert.deepEqual(parseDesign(by['inappdesign_bad_colour.json'])!.style, {}, 'a bad colour is ignored');
  const mixed = parseDesign({
    layout: 'modal',
    pages: [{ blocks: [{ type: 'heading', text: 'Hi' }, { type: 'video', url: 'https://x.example/a.mp4' }, { type: 'button', label: 'Go', actions: [{ type: 'openUrl', url: 'javascript:alert(1)' }, { type: 'close' }] }] }],
  })!;
  assert.deepEqual(mixed.pages[0]!.blocks.map((b) => b.type), ['heading', 'button'], 'an unknown block is dropped');
  const button = mixed.pages[0]!.blocks[1] as { actions: EngageAction[] };
  assert.deepEqual(button.actions, [{ type: 'close' }], 'a script link is dropped from the actions');
});

test('actions: parsing, safe links, route filling and running in order with the app first', async () => {
  assert.deepEqual(parseAction({ type: 'openScreen', route: '/cards/:id', params: { id: 'gold', n: 3 } }), { type: 'openScreen', route: '/cards/:id', params: { id: 'gold' } });
  assert.equal(parseAction({ type: 'openScreen', route: 'cards' }), null);
  assert.equal(parseAction({ type: 'track', event: 'Bad Name' }), null);
  assert.equal(parseAction({ type: 'page', page: 7 }), null);
  assert.equal(parseAction({ type: 'teleport' }), null);
  assert.equal(safeUrl('javascript:alert(1)'), null);
  assert.equal(safeUrl(' \tJaVaScRiPt:alert(1)'), null);
  assert.equal(safeUrl('data:text/html,hi'), null);
  assert.equal(safeUrl('myapp://home'), 'myapp://home');
  assert.equal(safeUrl('myapp://home', true), null, 'a web link must be http or https');
  assert.equal(safeUrl('/pay', true), '/pay');
  assert.equal(fillRoute('/transfer/:id', { id: 'a b' }), '/transfer/a%20b');
  assert.equal(fillRoute('/transfer/:id'), null);

  const log: string[] = [];
  const env = (onAction?: ActionEnv['onAction']): ActionEnv => ({
    onAction,
    close: () => log.push('close'),
    page: (n) => log.push(`page:${n}`),
    track: (e, v) => log.push(`track:${e}${v ? `:${v}` : ''}`),
    copy: (v) => void log.push(`copy:${v}`),
    pushPermission: () => void log.push('push'),
    openUrl: (u) => log.push(`open:${u}`),
    deepLink: (u) => log.push(`deep:${u}`),
  });
  const all: EngageAction[] = [
    { type: 'track', event: 'gold.tapped' },
    { type: 'openScreen', route: '/cards/:id', params: { id: 'gold' } },
    { type: 'openUrl', url: 'https://example.com/a' },
    { type: 'deepLink', url: 'myapp://cards' },
    { type: 'pushPermission' },
    { type: 'copy', value: 'GOLD25' },
    { type: 'page', page: 2 },
    { type: 'close' },
  ];
  const seen: string[] = [];
  await runActions(all, env(async (a) => (seen.push(a.type), a.type === 'openScreen')));
  assert.deepEqual(seen, ['openScreen', 'openUrl', 'deepLink', 'pushPermission'], 'the app is asked about screens, links and push only');
  assert.deepEqual(log, ['track:gold.tapped', 'open:https://example.com/a', 'deep:myapp://cards', 'push', 'copy:GOLD25', 'page:2', 'close'], 'handled actions are not repeated, the rest run in order');
  log.length = 0;
  await runActions(all.slice(2, 4), env(() => {
    throw new Error('the app broke');
  }));
  assert.deepEqual(log, ['open:https://example.com/a', 'deep:myapp://cards'], 'a handler that throws leaves the default');
  log.length = 0;
  await runActions([{ type: 'openUrl', url: 'javascript:alert(1)' }, { type: 'deepLink', url: 'data:text/html,x' }], env());
  assert.deepEqual(log, [], 'script links never open, even if a bad action got through');
});

test('registerScreens sends the routes once per start, again when they change, and fails quietly', async () => {
  const { engage, calls } = await rig([]);
  const sent = () => calls.filter((c) => c.path === '/v1/app/routes');
  assert.equal(await engage.registerScreens([{ route: '/transfer/:id', name: 'Transfer' }, { route: '/cards', name: 'Cards' }, { route: 'bad', name: 'Nope' }, { route: '/blank', name: ' ' }]), true);
  assert.equal(sent().length, 1);
  assert.deepEqual(sent()[0]!.body, { routes: [{ route: '/cards', name: 'Cards' }, { route: '/transfer/:id', name: 'Transfer' }] }, 'sorted, with bad entries left out');
  assert.equal(await engage.registerScreens([{ route: '/cards', name: 'Cards' }, { route: '/transfer/:id', name: 'Transfer' }]), true);
  assert.equal(sent().length, 1, 'the same list is not sent again');
  await engage.registerScreens([{ route: '/cards', name: 'My cards' }]);
  assert.equal(sent().length, 2, 'a changed list is sent');
  assert.equal(await engage.registerScreens([{ route: 'nope', name: 'x' }]), false);

  let up = false;
  const flaky = await FtEngage.init({
    publicKey: 'pk_test_v2',
    endpoint: 'https://api.example.com',
    platform: 'web',
    storage: new MemoryStorage(),
    flushIntervalMs: null,
    inApp: false,
    fetch: async () => {
      if (!up) throw new Error('offline');
      return { status: 200 };
    },
  });
  assert.equal(await flaky.registerScreens([{ route: '/a', name: 'A' }]), false, 'offline is silent');
  up = true;
  assert.equal(await flaky.registerScreens([{ route: '/a', name: 'A' }]), true, 'and tried again later');
});

test('every new session reports app.opened right after session.started, so the default trigger works', async () => {
  let clock = new Date('2026-12-01T10:00:00Z');
  const events: Array<{ name: string }> = [];
  const engage = await FtEngage.init({
    publicKey: 'pk_test_v2',
    endpoint: 'https://api.example.com',
    platform: 'web',
    storage: new MemoryStorage(),
    flushIntervalMs: null,
    inApp: false,
    now: () => clock,
    fetch: async (_u, init) => {
      if (init.body) events.push(...(JSON.parse(init.body).events ?? []));
      return { status: 200 };
    },
  });
  engage.screen('/home');
  engage.track('x.y');
  await engage.flush(true);
  assert.deepEqual(events.map((e) => e.name).slice(0, 3), ['session.started', 'app.opened', 'screen.viewed']);
  clock = new Date(clock.getTime() + 31 * 60_000);
  engage.track('x.z');
  await engage.flush(true);
  assert.equal(events.filter((e) => e.name === 'app.opened').length, 2, 'a new session opens the app again');
});

test('a message in the default trigger group appears on session start', async () => {
  const { engage } = await rig([message('welcome', null, { trigger: { event: 'app.opened' } })]);
  const seen: string[] = [];
  engage.inApp!.subscribe((m) => seen.push(m.id));
  engage.screen('/home');
  await tick();
  assert.deepEqual(seen, ['welcome']);
});

test('priority and the holdout decide what is offered; a held message is reported once and never drawn', async () => {
  const list = [
    message('low', null, { priority: 10, updatedAt: '2026-12-02T00:00:00.000Z' }),
    message('high', null, { priority: 90, updatedAt: '2026-12-01T00:00:00.000Z' }),
    message('held', null, { priority: 99, holdout: true }),
  ];
  const { engage, names } = await rig(list);
  const seen: string[] = [];
  engage.inApp!.subscribe((m) => seen.push(m.id));
  engage.track('promo.seen');
  await tick();
  assert.deepEqual(seen, ['high'], 'the higher priority wins, and the held message is not shown even at 99');
  await engine(engage).shown(engage.inApp!.messages.find((m) => m.id === 'high')!);
  engage.inApp!.dismissed(engage.inApp!.messages.find((m) => m.id === 'high')!);
  engage.track('promo.seen');
  await tick();
  const held = (await names()).filter(([n]: any[]) => n === 'inapp.held');
  assert.equal(held.length, 1, 'reported held only once');
  assert.equal(held[0]![1].message, 'held');
});

const engine = (e: FtEngage): InAppEngine => e.inApp!;

test('every valid design fixture draws in a shadow root and closes cleanly', async () => {
  for (const { file, design } of designs('valid')) {
    const { engage, names } = await rig([message('m', design)]);
    const doc = dom();
    const stop = mountInApp(engage, { document: doc });
    engage.track('promo.seen');
    await tick();
    const root = shadowOf(doc);
    assert.ok(root, `${file}: drawn in a shadow root`);
    const host = doc.body.children[0] as Element;
    assert.equal(host.hasAttribute('data-engage-sensitive'), true, `${file}: kept out of screen reading and replay`);
    const card = root.querySelector('.card') as Element;
    assert.ok(card, `${file}: has a card`);
    assert.equal(card.getAttribute('role'), design.layout === 'banner' ? 'status' : 'dialog', file);
    assert.equal(root.querySelector('.wrap')!.className.split(' ')[1], design.layout, `${file}: layout class`);
    key(doc, 'Escape');
    assert.equal(doc.body.children.length, 0, `${file}: Esc closes`);
    const reported = (await names()).map(([n]: any[]) => n);
    assert.deepEqual(reported, ['inapp.shown', 'inapp.dismissed'], `${file}: shown then dismissed`);
    stop();
  }
});

const carousel = JSON.parse(readFileSync(new URL('inappdesign_carousel.json', fixtureDir('valid')), 'utf8'));

test('the carousel turns pages with dots, arrow keys, swipes and the page action', async () => {
  const { engage } = await rig([message('m', carousel)]);
  const doc = dom();
  mountInApp(engage, { document: doc });
  engage.track('promo.seen');
  await tick();
  const root = shadowOf(doc)!;
  const visible = () => Array.from(root.querySelectorAll('.page')).map((p) => !(p as Element).hasAttribute('hidden'));
  assert.deepEqual(visible(), [true, false, false]);
  assert.equal(root.querySelectorAll('.dot').length, 3);
  press(root.querySelectorAll('.dot')[2]);
  assert.deepEqual(visible(), [false, false, true]);
  key(doc, 'ArrowLeft');
  assert.deepEqual(visible(), [false, true, false]);
  key(doc, 'ArrowRight');
  key(doc, 'ArrowRight');
  assert.deepEqual(visible(), [false, false, true], 'stops at the last page');
  const pages = root.querySelector('.pages') as Element;
  const point = (type: string, x: number) => {
    const e: any = new (doc.defaultView as any).Event(type);
    e.clientX = x;
    pages.dispatchEvent(e);
  };
  point('pointerdown', 200);
  point('pointerup', 100);
  assert.deepEqual(visible(), [false, false, true], 'a swipe past the end stays');
  point('pointerdown', 100);
  point('pointerup', 200);
  assert.deepEqual(visible(), [false, true, false], 'a swipe right goes back');
  press(buttons(root, 'Next')[0]);
  assert.deepEqual(visible(), [false, false, true], 'a button with a page action turns the page');
  assert.equal(root.querySelector('.dots [aria-current=true]')!.getAttribute('aria-label'), 'Page 3 of 3');
});

test('a button runs its actions in order: the app handles the screen, the SDK tracks and closes; one tap is reported', async () => {
  const gold = {
    layout: 'modal',
    pages: [
      {
        blocks: [
          { type: 'heading', text: 'Meet Gold' },
          { type: 'button', label: 'Get it', style: 'primary', actions: [{ type: 'track', event: 'gold.tapped', value: 'hero' }, { type: 'openScreen', route: '/cards/:id', params: { id: 'gold' } }, { type: 'close' }] },
          { type: 'button', label: 'Later', style: 'text', actions: [{ type: 'close' }] },
        ],
      },
    ],
  };
  const { engage, names } = await rig([message('m', gold)]);
  const doc = dom();
  const handled: EngageAction[] = [];
  mountInApp(engage, { document: doc, onAction: (a) => (handled.push(a), true) });
  engage.track('promo.seen');
  await tick();
  const root = shadowOf(doc)!;
  press(buttons(root, 'Get it')[0]);
  await tick();
  assert.deepEqual(handled, [{ type: 'openScreen', route: '/cards/:id', params: { id: 'gold' } }]);
  assert.equal(doc.body.children.length, 0, 'closed by the close action');
  const reported = await names();
  assert.deepEqual(reported.map(([n]: any[]) => n), ['inapp.shown', 'inapp.clicked', 'gold.tapped'], 'one tap is reported, then the tracked event');
  assert.equal(reported[1]![1].button, 'Get it');
  assert.equal(reported[2]![1].value, 'hero');
  assert.equal(reported[2]![1].message, 'm');
  assert.equal(reported.filter(([n]: any[]) => n === 'inapp.dismissed').length, 0, 'a tap is not also a dismissal');
});

test('a button that only closes counts as a dismissal, not a tap', async () => {
  const d = { layout: 'modal', pages: [{ blocks: [{ type: 'heading', text: 'Hi' }, { type: 'button', label: 'Not now', style: 'text', actions: [{ type: 'close' }] }] }] };
  const { engage, names } = await rig([message('m', d)]);
  const doc = dom();
  mountInApp(engage, { document: doc });
  engage.track('promo.seen');
  await tick();
  press(buttons(shadowOf(doc)!, 'Not now')[0]);
  await tick();
  assert.deepEqual((await names()).map(([n]: any[]) => n), ['inapp.shown', 'inapp.dismissed']);
});

test('image hotspots run their actions; links the app does not handle open, scripts never do', async () => {
  const d = {
    layout: 'image',
    pages: [
      {
        blocks: [
          {
            type: 'image',
            url: 'https://cdn.example.com/a.png',
            alt: 'Offer',
            aspect: 'tall',
            hotspots: [
              { x: 0.1, y: 0.2, w: 0.5, h: 0.1, label: 'Shop now', actions: [{ type: 'openUrl', url: 'https://example.com/shop' }, { type: 'close' }] },
              { x: 0, y: 0, w: 0.1, h: 0.1, label: 'Evil', actions: [{ type: 'openUrl', url: 'javascript:alert(1)' }] },
            ],
          },
        ],
      },
    ],
  };
  const { engage, names } = await rig([message('m', d)]);
  const doc = dom();
  const opened: string[] = [];
  mountInApp(engage, { document: doc, open: (u) => opened.push(u) });
  engage.track('promo.seen');
  await tick();
  const root = shadowOf(doc)!;
  assert.equal(root.querySelectorAll('.hot').length, 1, 'the script hotspot was dropped when read');
  const hot = root.querySelector('.hot') as Element;
  assert.equal(hot.getAttribute('aria-label'), 'Shop now');
  assert.match(hot.getAttribute('style') ?? '', /left:10%;top:20%;width:50%;height:10%/);
  press(hot);
  await tick();
  assert.deepEqual(opened, ['https://example.com/shop']);
  assert.deepEqual((await names()).map(([n]: any[]) => n), ['inapp.shown', 'inapp.clicked']);
});

test('rating, countdown, code, spacer, divider and the image fallback', async () => {
  const until = new Date(Date.now() + 90_061_000).toISOString();
  const d = {
    layout: 'modal',
    pages: [
      {
        blocks: [
          { type: 'image', url: 'https://cdn.example.com/a.png', alt: 'A', aspect: 'wide' },
          { type: 'rating', kind: 'emoji', event: 'nps.rated', label: 'How was it?' },
          { type: 'rating', kind: 'stars', event: 'nps.stars' },
          { type: 'countdown', until, label: 'Ends in' },
          { type: 'countdown', until: '2020-01-01T00:00:00Z' },
          { type: 'code', code: 'GOLD25', label: 'Use code' },
          { type: 'divider' },
          { type: 'spacer', size: 20 },
        ],
      },
    ],
  };
  const { engage, names } = await rig([message('m', d)]);
  const doc = dom();
  const copied: string[] = [];
  (globalThis as any).navigator ?? Object.defineProperty(globalThis, 'navigator', { value: {}, configurable: true });
  const nav = globalThis.navigator as any;
  const had = nav.clipboard;
  Object.defineProperty(nav, 'clipboard', { value: { writeText: async (t: string) => void copied.push(t) }, configurable: true });
  const stop = mountInApp(engage, { document: doc });
  engage.track('promo.seen');
  await tick();
  const root = shadowOf(doc)!;
  const img = root.querySelector('img') as Element;
  assert.equal(img.getAttribute('alt'), 'A');
  const errored = new (doc.defaultView as any).Event('error');
  img.dispatchEvent(errored);
  assert.match((img.parentNode as Element).getAttribute('style') ?? '', /display:none/, 'a broken image hides cleanly');

  const faces = Array.from(root.querySelectorAll('.face'));
  assert.equal(faces.length, 5);
  press(faces[3]);
  assert.equal(faces[3]!.getAttribute('aria-pressed'), 'true');
  assert.equal(faces[3]!.className.includes('on'), true);
  const stars = Array.from(root.querySelectorAll('.star')).filter((s) => !s.className.includes('face'));
  press(stars[2]);
  assert.deepEqual(stars.map((s) => s.className.includes('on')), [true, true, true, false, false], 'stars fill up to the chosen one');

  const clocks = Array.from(root.querySelectorAll('.cd b')).map((b) => b.textContent);
  assert.match(clocks[0]!, /^1d 01:0[01]:\d\d$/);
  assert.equal(clocks[1], 'Ended');
  const copy = buttons(root, 'Copy')[0]!;
  press(copy);
  await tick();
  assert.deepEqual(copied, ['GOLD25']);
  assert.equal(copy.textContent, 'Copied');
  assert.equal(root.querySelector('hr') !== null, true);
  assert.equal(root.querySelector('div[style="height:20px"]') !== null, true);
  const reported = await names();
  assert.deepEqual(
    reported.filter(([n]: any[]) => n.startsWith('nps.')).map(([n, p]: any[]) => [n, p.value]),
    [['nps.rated', '4'], ['nps.stars', '3']],
  );
  stop();
  if (had === undefined) delete nav.clipboard;
  else Object.defineProperty(nav, 'clipboard', { value: had, configurable: true });
});

test('dialogs close with Esc or a tap outside, keep Tab inside, and a banner is not a trap', async () => {
  const d = { layout: 'modal', pages: [{ blocks: [{ type: 'heading', text: 'Hi' }, { type: 'button', label: 'One', style: 'primary', actions: [{ type: 'close' }] }, { type: 'button', label: 'Two', style: 'secondary', actions: [{ type: 'close' }] }] }] };
  const { engage } = await rig([message('m', d), message('b', { ...d, layout: 'banner', position: 'bottom' }, { trigger: { event: 'banner.seen' } })]);
  const doc = dom();
  mountInApp(engage, { document: doc });
  engage.track('promo.seen');
  await tick();
  const root = shadowOf(doc)!;
  const focusable = Array.from(root.querySelectorAll('button')) as unknown as Array<HTMLElement & { focused?: boolean }>;
  assert.deepEqual(focusable.map((b) => b.textContent), ['One', 'Two', '×']);
  for (const b of focusable) b.focus = () => void (focusable.forEach((x) => (x.focused = false)), (b.focused = true));
  (root as any).activeElement = focusable[2];
  const tab = key(doc, 'Tab');
  assert.equal(tab.defaultPrevented, true, 'Tab from the last control wraps to the first');
  assert.equal(focusable[0]!.focused, true);
  (root as any).activeElement = focusable[0];
  const back = key(doc, 'Tab', { shiftKey: true });
  assert.equal(back.defaultPrevented, true, 'Shift+Tab from the first control wraps to the last');
  assert.equal(focusable[2]!.focused, true);
  (root as any).activeElement = focusable[1];
  assert.equal(key(doc, 'Tab').defaultPrevented, false, 'Tab in the middle moves on its own');
  press(root.querySelector('.wrap'));
  assert.equal(doc.body.children.length, 0, 'a tap outside closes');

  engage.track('banner.seen');
  await tick();
  const bannerRoot = shadowOf(doc)!;
  assert.equal(bannerRoot.querySelector('.card')!.getAttribute('role'), 'status');
  assert.equal(key(doc, 'Tab').defaultPrevented, false, 'a banner does not hold the focus');
  press(bannerRoot.querySelector('.wrap'));
  assert.equal(doc.body.children.length, 1, 'a tap beside a banner does nothing');
  key(doc, 'Escape');
  assert.equal(doc.body.children.length, 0);
});

test('style overrides, no close button, no outside tap and no animation are honoured; dark mode and reduced motion are in the styles', async () => {
  const d = {
    layout: 'sheet',
    pages: [{ blocks: [{ type: 'text', text: 'Hello' }] }],
    style: { background: '#101820', text: '#FAFAFA', accent: '#FF6600', buttonText: '#000000', radius: 8, overlay: 0.7, dismissOnTapOutside: false, closeButton: false, animation: 'none' },
  };
  const { engage } = await rig([message('m', d)]);
  const doc = dom();
  mountInApp(engage, { document: doc });
  engage.track('promo.seen');
  await tick();
  const root = shadowOf(doc)!;
  const css = root.querySelector('style')!.textContent!;
  assert.match(css, /--bg:#101820;--fg:#FAFAFA;--ac:#FF6600;--bt:#000000;--r:8px;--ov:0\.7/);
  assert.match(css, /prefers-color-scheme:dark/);
  assert.match(css, /prefers-reduced-motion:reduce/);
  assert.equal(root.querySelector('.x'), null, 'no close button');
  assert.equal(root.querySelector('.card')!.className.includes('a-none'), true);
  press(root.querySelector('.wrap'));
  assert.equal(doc.body.children.length, 1, 'a tap outside does nothing');
  key(doc, 'Escape');
  assert.equal(doc.body.children.length, 0, 'Esc still closes');
});

test('a custom design goes to onCustom, which reports taps and the close; without it the fallback page is drawn', async () => {
  const d = { layout: 'custom', pages: [{ blocks: [{ type: 'heading', text: 'Fallback' }] }], custom: { kind: 'survey', questions: ['How are we doing?'] } };
  const { engage, names } = await rig([message('m', d)]);
  const doc = dom();
  let got: any = null;
  const stop = mountInApp(engage, { document: doc, onCustom: (info) => (got = info) });
  engage.track('promo.seen');
  await tick();
  assert.equal(doc.body.children.length, 0, 'the app draws it, the SDK does not');
  assert.equal(got.id, 'm');
  assert.deepEqual(got.custom, { kind: 'survey', questions: ['How are we doing?'] });
  got.tap('Answer');
  got.tap('Again');
  got.close();
  assert.deepEqual((await names()).map(([n, p]: any[]) => [n, p.button ?? null]), [['inapp.shown', null], ['inapp.clicked', 'Answer']], 'one tap, and no dismissal after it');
  stop();

  const plain = await rig([message('m', d)]);
  const doc2 = dom();
  mountInApp(plain.engage, { document: doc2 });
  plain.engage.track('promo.seen');
  await tick();
  assert.equal(shadowOf(doc2)!.querySelector('h2')!.textContent, 'Fallback');
});

test('plain messages still draw as before and now send links through onAction', async () => {
  const welcome = { id: 'w', trigger: { event: 'promo.seen' }, layout: 'modal', title: 'Hi', body: 'Welcome', buttonLabel: 'Go', actionUrl: 'myapp://home', delaySeconds: 0, maxShows: 3, minHoursBetween: 0 };
  const { engage } = await rig([welcome]);
  const doc = dom();
  const asked: EngageAction[] = [];
  mountInApp(engage, { document: doc, onAction: (a) => (asked.push(a), true) });
  engage.track('promo.seen');
  await tick();
  const go = shadowOf(doc)!.querySelector('.go')!;
  press(go);
  await tick();
  assert.deepEqual(asked, [{ type: 'deepLink', url: 'myapp://home' }]);
  assert.equal(parseInApp(welcome)!.design, null);
});
