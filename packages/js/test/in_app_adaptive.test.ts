import test from 'node:test';
import assert from 'node:assert/strict';
import { registerHooks } from 'node:module';
import { parseHTML } from 'linkedom';
import { FtEngage, MemoryStorage, toHexColor, mappedScheme, familyName } from '../src/index.ts';
import type { EngageConfig } from '../src/index.ts';
import { mountInApp, mountSlot } from '../src/web.ts';
import { webAppLook, webLookEnv } from '../src/in_app_theme_web.ts';

const tick = (ms = 5) => new Promise((r) => setTimeout(r, ms));

/** A page whose computed styles are what the test says they are. */
const page = (styles: { root?: Record<string, string>; body?: Record<string, string> } = {}, extra: { width?: number; height?: number; media?: string[] } = {}) => {
  const { document, window } = parseHTML('<!doctype html><html><head></head><body><div id="slot"></div></body></html>');
  const state = { styles, media: extra.media ?? [] };
  Object.defineProperty(document, 'defaultView', {
    configurable: true,
    value: {
      innerWidth: extra.width ?? 360,
      innerHeight: extra.height ?? 780,
      MutationObserver: window.MutationObserver,
      matchMedia: (q: string) => ({ matches: state.media.includes(q), addEventListener: () => undefined, removeEventListener: () => undefined }),
      addEventListener: () => undefined,
      removeEventListener: () => undefined,
      getComputedStyle: (el: unknown) => ({ getPropertyValue: (n: string) => (el === document.documentElement ? state.styles.root?.[n] : (state.styles.body?.[n] ?? state.styles.root?.[n])) ?? '' }),
    },
  });
  return { document: document as unknown as Document, state, body: document.body as any };
};

const brand = {
  root: { '--engage-primary': '#0b7a5a', '--engage-on-primary': '#fff', '--engage-radius': '12px', '--engage-font': 'Inter', 'font-size': '16px' },
  body: { 'background-color': 'rgb(255, 248, 240)', color: 'rgb(42, 30, 18)', 'font-family': '"Outfit", sans-serif', 'font-size': '15px' },
};

const actions = [{ type: 'close' }];
const adaptive = (extra: Record<string, unknown> = {}) => ({
  layout: 'modal',
  adapt: 1,
  pages: [
    {
      blocks: [
        { type: 'heading', text: 'Pay your bill' },
        { type: 'text', text: 'Due on Friday.', align: 'end' },
        { type: 'button', label: 'Pay', actions: [{ type: 'track', event: 'bill.pay' }, { type: 'close' }], row: 1 },
        { type: 'button', label: 'Later', style: 'text', actions, row: 1 },
      ],
    },
  ],
  ...extra,
});

const feed = (design: unknown, extra: Record<string, unknown> = {}) => ({ id: 'm1', trigger: { event: 'promo.seen' }, layout: 'modal', title: 'T', body: 'B', delaySeconds: 0, maxShows: 5, minHoursBetween: 0, design, ...extra });

const rig = async (messages: unknown[], config: Partial<EngageConfig> = {}) => {
  const calls: Array<{ path: string; query: URLSearchParams; body: any }> = [];
  const server = { messages, status: {} as Record<string, number> };
  const storage = config.storage ?? new MemoryStorage();
  let now = Date.parse('2026-12-26T10:00:00Z');
  const engage = await FtEngage.init({
    publicKey: 'pk_test_adapt',
    endpoint: 'https://api.example.com',
    platform: 'web',
    storage,
    flushIntervalMs: null,
    timezone: 'Africa/Lagos',
    now: () => new Date(now),
    fetch: async (url, init) => {
      const u = new URL(url);
      calls.push({ path: u.pathname, query: u.searchParams, body: init.body ? JSON.parse(init.body) : null });
      return { status: server.status[u.pathname] ?? 200, text: async () => JSON.stringify({ messages: server.messages }) };
    },
    ...config,
  });
  await engage.inApp!.refresh(true);
  const events = async () => {
    await engage.flush(true);
    const sent = calls.flatMap((c) => (c.path === '/v1/graphql' ? (c.body.variables.input.events?.events ?? []) : c.path === '/v1/events' ? c.body.events : []));
    return sent.filter((e: any) => /^(inapp\.|bill\.)/.test(e.name)).map((e: any) => [e.name, e.props.message]);
  };
  const of = (path: string) => calls.filter((c) => c.path === path);
  return { engage, calls, server, events, of, later: (ms: number) => (now += ms), storage };
};

const open = async (design: unknown, p = page(brand), options: Record<string, unknown> = {}) => {
  const r = await rig([feed(design)], { shareDesign: false });
  const stop = mountInApp(r.engage, { document: p.document, ...options });
  await tick(20);
  r.engage.track('promo.seen');
  await tick(20);
  const host = p.body.children[p.body.children.length - 1];
  const root = host.shadowRoot;
  const q = (s: string) => root.querySelector(s);
  const css = () => q('style').textContent as string;
  return { ...r, p, host, root, q, css, stop };
};

test('colours are read from hex and rgb, and see-through ones are blended', () => {
  assert.equal(toHexColor('#abc'), '#AABBCC');
  assert.equal(toHexColor('rgb(255, 248, 240)'), '#FFF8F0');
  assert.equal(toHexColor('rgba(0, 0, 0, 0)'), null);
  assert.equal(toHexColor('rgba(0,0,0,0.5)', '#FFFFFF'), '#808080');
  assert.equal(toHexColor('tomato'), null);
  assert.deepEqual(mappedScheme(true, { primary: '#111111', dark: { primary: '#222222' }, muted: '#333333' }), { primary: '#222222', onSurfaceMuted: '#333333' });
  assert.equal(familyName('-apple-system, "Segoe UI"'), undefined);
  assert.equal(familyName('"Outfit", sans-serif'), 'Outfit');
});

test('the page gives the background, text, font and light or dark; CSS variables declare the rest', () => {
  const env = webLookEnv(page(brand).document);
  assert.deepEqual(env.auto, { colors: { surface: '#FFF8F0', onSurface: '#2A1E12' }, font: '"Outfit", sans-serif', baseSize: 15 });
  assert.equal(env.dark, false);
  assert.equal(env.mapped?.light?.primary, '#0B7A5A');
  assert.equal(env.mapped?.dark?.primary, undefined);
  assert.equal(env.mapped?.card, 12);
  assert.equal(env.mapped?.font, 'Inter');
  const night = webLookEnv(page({ body: { 'background-color': '#101418', color: '#eee' }, root: { '--engage-primary': '#7BD8C0' } }).document);
  assert.equal(night.dark, true);
  assert.equal(night.mapped?.dark?.primary, '#7BD8C0');
  const bare = webLookEnv(page({ root: { 'color-scheme': 'dark' } }, { media: [] }).document);
  assert.equal(bare.dark, true);
  assert.deepEqual(bare.auto?.colors, {});
  assert.equal(webLookEnv(page({}, { media: ['(prefers-color-scheme: dark)'] }).document).dark, true);
  const big = webLookEnv(page({ root: { 'font-size': '24px', direction: 'rtl' }, body: { 'font-size': '24px', direction: 'rtl' } }).document);
  assert.equal(big.textScale, 1.5);
  assert.equal(big.auto?.baseSize, 16);
  assert.equal(big.rtl, true);
  const declared = webLookEnv(page(brand).document, { design: { primary: '#AA0000' }, style: { accent: '#00AA00', radius: 3 } });
  assert.equal(declared.mapped?.light?.primary, '#AA0000');
  assert.equal(declared.mapped?.card, 12);
});

test('an adaptive design takes the page colours, font and radius, aligns blocks and puts a row side by side', async () => {
  const d = await open(adaptive());
  assert.match(d.css(), /background:#FFF8F0;color:#2A1E12;border-radius:12px/);
  assert.match(d.css(), /\.primary\{background:#0B7A5A;color:#FFFFFF/);
  assert.match(d.css(), /font-family:Inter,/);
  assert.match(d.css(), /width:328px/);
  assert.equal(d.q('.wrap').className, 'wrap modal p-dialog center');
  assert.equal(d.q('.wrap').getAttribute('dir'), 'ltr');
  const boxes = [...d.root.querySelectorAll('.page > .b')].map((n: any) => n.className);
  assert.deepEqual(boxes, ['b al-center', 'b al-end', 'b row']);
  assert.deepEqual([...d.root.querySelectorAll('.row > .b')].map((n: any) => n.className), ['b al-center btnb', 'b al-center btnb']);
  assert.ok(d.q('.head .x'), 'the close button has its own row');
  d.q('.primary').dispatchEvent(new (parseHTML('<i></i>').window.Event)('click'));
  await tick();
  assert.deepEqual(await d.events(), [['inapp.shown', 'm1'], ['inapp.clicked', 'm1'], ['bill.pay', 'm1']]);
  assert.equal(d.p.body.children.length, 1);
  d.stop();
});

test('a campaign colour wins, dark mode uses the dark pair, and the look follows the page while open', async () => {
  const p = page(brand);
  const d = await open(adaptive({ style: { accent: '#C2185B', buttonText: '#FFFFFF', dark: { accent: '#FF6F9C', buttonText: '#000000' } } }), p);
  assert.match(d.css(), /\.primary\{background:#C2185B/);
  p.state.styles = { body: { 'background-color': '#101418', color: '#eeeeee' }, root: { direction: 'rtl' } };
  p.document.documentElement.setAttribute('dir', 'rtl');
  await tick(200);
  assert.match(d.css(), /\.primary\{background:#FF6F9C;color:#000000/);
  assert.match(d.css(), /background:#101418/);
  assert.equal(d.q('.wrap').getAttribute('dir'), 'rtl');
  d.stop();
});

test('large text stacks a row, a narrow sheet sits at the bottom and no motion means none', async () => {
  const p = page({ root: { 'font-size': '24px' }, body: {} }, { media: ['(prefers-reduced-motion: reduce)'] });
  const d = await open(adaptive({ layout: 'sheet' }), p);
  assert.equal(d.q('.wrap').className, 'wrap sheet p-sheet bottom');
  const wide = await open(adaptive({ layout: 'sheet' }), page(brand, { width: 1280 }));
  assert.equal(wide.q('.wrap').className, 'wrap sheet p-dialog center');
  wide.stop();
  assert.equal(d.q('.row').className, 'b row stacked');
  assert.equal(d.q('.card').className, 'card a-none');
  assert.match(d.css(), /p\{margin:0;font-size:24px/);
  d.stop();
});

test('a short banner cuts long text and offers More; a short modal puts the picture beside the text', async () => {
  const p = page({}, { width: 740, height: 360 });
  const d = await open(adaptive({ layout: 'banner' }), p);
  const text = d.q('p');
  assert.equal(text.className, 'clamp');
  d.stop();
  const picture = { layout: 'modal', adapt: 1, pages: [{ blocks: [{ type: 'image', url: 'https://cdn.example.com/a.png' }, { type: 'text', text: 'Hi' }] }] };
  const beside = await open(picture, page({}, { width: 740, height: 360 }));
  assert.equal(beside.root.querySelectorAll('.beside > *').length, 2);
  beside.stop();
});

const banner = (title: string) => ({ layout: 'banner', adapt: 1, pages: [{ blocks: [{ type: 'heading', text: title }, { type: 'button', label: 'Go', actions: [{ type: 'openScreen', route: '/cards' }] }] }] });
const slotted = (id: string, title: string, extra: Record<string, unknown> = {}) => feed(banner(title), { id, slot: 'home_top', trigger: { event: 'app.opened' }, layout: 'banner', ...extra });

test('a slot message never shows over the app, and the feed is asked with renderer=2', async () => {
  const r = await rig([slotted('s1', 'In a slot')], { shareDesign: false });
  const p = page(brand);
  const stop = mountInApp(r.engage, { document: p.document });
  await tick(30);
  r.engage.track('app.opened');
  r.engage.track('screen.viewed');
  await tick(30);
  assert.equal(p.body.children.length, 1);
  const asked = r.of('/v1/in-app');
  assert.equal(asked[0]!.query.get('renderer'), null);
  assert.equal(asked.at(-1)!.query.get('renderer'), '2');
  stop();
  const again = await rig([], { storage: r.storage, shareDesign: false });
  assert.equal(again.of('/v1/in-app')[0]!.query.get('renderer'), '2');
});

test('a slot draws the highest priority message inside the page, counts one view, and a close hands over to the next', async () => {
  const r = await rig([slotted('low', 'Low', { priority: 10 }), slotted('high', 'High', { priority: 90 }), slotted('held', 'Held', { priority: 99, holdout: true }), slotted('other', 'Other', { slot: 'side', priority: 100 })], { shareDesign: false });
  const p = page(brand);
  const target = p.document.querySelector('#slot') as unknown as HTMLElement;
  const stop = mountSlot(r.engage, target, 'home_top', { screen: 'Home' });
  await tick(30);
  const root = () => (target as any).firstElementChild.shadowRoot;
  assert.equal(root().querySelector('h2').textContent, 'High');
  assert.equal(root().querySelector('.wrap').className, 'wrap banner slot');
  assert.equal(root().querySelector('.card').getAttribute('role'), 'region');
  assert.notEqual(target.style.display, 'none');
  assert.equal((target as any).children.length, 1);
  root().querySelector('.x').dispatchEvent(new (parseHTML('<i></i>').window.Event)('click'));
  assert.equal(root().querySelector('h2').textContent, 'Low');
  root().querySelector('.x').dispatchEvent(new (parseHTML('<i></i>').window.Event)('click'));
  assert.equal((target as any).children.length, 0);
  assert.equal(target.style.display, 'none', 'an empty slot takes no space');
  assert.deepEqual(await r.events(), [
    ['inapp.held', 'held'],
    ['inapp.shown', 'high'],
    ['inapp.dismissed', 'high'],
    ['inapp.shown', 'low'],
    ['inapp.dismissed', 'low'],
  ]);
  stop();
  const back = mountSlot(r.engage, target, 'home_top');
  assert.equal((target as any).children.length, 0, 'a closed message stays closed');
  back();
});

test('a slot empties when the person says no to consent', async () => {
  const r = await rig([slotted('a', 'Agreed')], { shareDesign: false, requireConsent: false });
  const p = page(brand);
  const target = p.document.querySelector('#slot') as unknown as HTMLElement;
  const stop = mountSlot(r.engage, target, 'home_top');
  assert.equal((target as any).children.length, 1);
  await r.engage.setConsent(false);
  assert.equal((target as any).children.length, 0);
  stop();
});

test('cached slot content is there at once, and new content replaces it without an app change', async () => {
  const first = await rig([slotted('a', 'Cached')], { shareDesign: false });
  const offline = await rig([], { storage: first.storage, shareDesign: false, fetch: async () => ({ status: 503 }) });
  const p = page(brand);
  const target = p.document.querySelector('#slot') as unknown as HTMLElement;
  const stop = mountSlot(offline.engage, target, 'home_top');
  assert.equal((target as any).firstElementChild.shadowRoot.querySelector('h2').textContent, 'Cached');
  stop();
  assert.equal((target as any).children.length, 0);
  const live = mountSlot(first.engage, target, 'home_top');
  first.server.messages = [slotted('b', 'New')];
  await first.engage.inApp!.refresh(true);
  assert.equal((target as any).firstElementChild.shadowRoot.querySelector('h2').textContent, 'New');
  live();
});

test('slots are reported together, resent only for a new one or after a day, and never without consent', async () => {
  const r = await rig([], { appVersion: '3.2.0', shareDesign: false });
  void r.engage.slotSeen({ id: 'home_top', screen: 'Home', width: 328.4 });
  const sent = await r.engage.slotSeen({ id: 'side', height: 9000 });
  assert.equal(sent, true);
  assert.deepEqual(r.of('/v1/slots')[0]!.body, {
    v: 1,
    installId: r.engage.id,
    platform: 'web',
    sdk: 'web',
    sdkVersion: r.of('/v1/slots')[0]!.body.sdkVersion,
    build: 'release',
    appVersion: '3.2.0',
    slots: [{ id: 'home_top', screen: 'Home', width: 328 }, { id: 'side', height: 4000 }],
  });
  assert.equal(await r.engage.slotSeen({ id: 'side', width: 100 }), false);
  r.later(86_400_000);
  assert.equal(await r.engage.slotSeen({ id: 'side' }), true);
  assert.equal(await r.engage.slotSeen({ id: 'Bad id' }), false);
  await r.engage.setConsent(false);
  assert.equal(await r.engage.slotSeen({ id: 'home_top' }), false);
  assert.equal(r.of('/v1/slots').length, 2);
});

test('a server without slots is not asked again until the app changes', async () => {
  const r = await rig([], { shareDesign: false });
  r.server.status['/v1/slots'] = 404;
  assert.equal(await r.engage.slotSeen({ id: 'home_top' }), false);
  assert.equal(await r.engage.slotSeen({ id: 'side' }), false);
  assert.equal(r.of('/v1/slots').length, 1);
});

test('the app look carries brand values only, both modes once seen, at most daily and not when switched off', async () => {
  const r = await rig([]);
  const day = webAppLook(page(brand).document)!;
  assert.equal(await r.engage.reportAppLook(day), true);
  const body = r.of('/v1/app-look')[0]!.body;
  assert.deepEqual(body.schemes, { light: { primary: '#0B7A5A', onPrimary: '#FFFFFF', surface: '#FFF8F0', onSurface: '#2A1E12' }, dark: null });
  assert.deepEqual(body.type, { family: 'Inter', baseSize: 15 });
  assert.deepEqual(body.shape, { card: 12 });
  assert.equal(body.sources.primary, 'mapped');
  assert.equal(body.sources.surface, 'auto');
  assert.deepEqual(Object.keys(body).sort(), ['build', 'installId', 'platform', 'schemes', 'sdk', 'sdkVersion', 'shape', 'sources', 'type', 'v']);
  assert.equal(await r.engage.reportAppLook(day), false);
  r.later(86_400_000);
  const night = webAppLook(page({ body: { 'background-color': '#101418', color: '#eee' } }).document)!;
  assert.equal(await r.engage.reportAppLook(night), true);
  const both = r.of('/v1/app-look')[1]!.body.schemes;
  assert.equal(both.light.surface, '#FFF8F0');
  assert.equal(both.dark.surface, '#101418');
  assert.equal(webAppLook(page(brand, { media: ['(prefers-contrast: more)'] }).document), null);
  assert.equal(webAppLook(page().document), null);
  const off = await rig([], { shareDesign: false });
  assert.equal(await off.engage.reportAppLook(day), false);
  const consent = await rig([], { requireConsent: true });
  assert.equal(await consent.engage.reportAppLook(day), false);
  assert.equal(off.of('/v1/app-look').length + consent.of('/v1/app-look').length, 0);
});

test('the React components mount the slot into their element and take it down', async () => {
  const effects: Array<() => void | (() => void)> = [];
  const refs: Array<{ current: any }> = [];
  (globalThis as any).reactStub = {
    createElement: (type: string, props: unknown) => ({ type, props }),
    useEffect: (effect: () => void | (() => void)) => effects.push(effect),
    useRef: (initial: unknown) => {
      const ref = { current: initial };
      refs.push(ref);
      return ref;
    },
  };
  const source = 'const r=globalThis.reactStub;export const createElement=r.createElement,useEffect=r.useEffect,useRef=r.useRef;';
  registerHooks({ resolve: (s, c, next) => (s === 'react' ? { url: `data:text/javascript,${encodeURIComponent(source)}`, shortCircuit: true } : next(s, c)) });
  const { EngageSlot } = await import('../src/react.ts');
  const r = await rig([slotted('a', 'From React')], { shareDesign: false });
  const p = page(brand);
  const target = p.document.querySelector('#slot') as any;
  const element = EngageSlot({ engage: r.engage, id: 'home_top' }) as any;
  assert.equal(element.type, 'div');
  element.props.ref.current = target;
  const cleanup = effects[0]!() as () => void;
  assert.equal(target.firstElementChild.shadowRoot.querySelector('h2').textContent, 'From React');
  cleanup();
  assert.equal(target.children.length, 0);
});
