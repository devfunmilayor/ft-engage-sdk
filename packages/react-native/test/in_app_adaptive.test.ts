import { render } from './support/render.ts';
import type { Node } from './support/render.ts';
import test from 'node:test';
import assert from 'node:assert/strict';
import { FtEngage, MemoryStorage, resolveLook, parseDesign } from '@ft-engage/sdk';
import { device } from './support/react_native_stub.ts';
import { rnAppLook, rnLookEnv } from '../src/in_app_theme.ts';

const { EngageInApp } = await import('../src/in_app_view.ts');
const { EngageSlot } = await import('../src/slot.ts');
const { rowStacks } = await import('../src/in_app_adaptive.ts');

const tick = (ms = 5) => new Promise((r) => setTimeout(r, ms));
const theme = { dark: false, colors: { primary: 'rgb(11, 122, 90)', card: '#FFF8F0', text: '#2A1E12', border: '#E5D5C3' }, fonts: { regular: { fontFamily: 'Inter' }, heavy: { fontFamily: 'System' } } };
const actions = [{ type: 'close' }];
const pages = [
  {
    blocks: [
      { type: 'heading', text: 'Pay your bill' },
      { type: 'text', text: 'Due on Friday.', align: 'end' },
      { type: 'button', label: 'Pay', actions: [{ type: 'track', event: 'bill.pay' }, { type: 'close' }], row: 1 },
      { type: 'button', label: 'Later', style: 'text', actions, row: 1 },
    ],
  },
];
const design = { layout: 'modal', adapt: 1, pages };
const message = (id: string, d: unknown, extra: Record<string, unknown> = {}) => ({ id, trigger: { event: 'promo.seen' }, layout: 'modal', title: 'T', body: 'B', delaySeconds: 0, maxShows: 5, minHoursBetween: 0, design: d, ...extra });

const rig = async (messages: unknown[], shareDesign = false) => {
  Object.assign(device, { dark: false, width: 360, height: 780, fontScale: 1, rtl: false, os: 'android' });
  const calls: Array<{ path: string; search: string; body: any }> = [];
  const engage = await FtEngage.init({
    publicKey: 'pk_test_rn',
    endpoint: 'https://api.example.com',
    platform: 'android',
    sdk: 'react-native',
    storage: new MemoryStorage(),
    flushIntervalMs: null,
    timezone: 'Africa/Lagos',
    shareDesign,
    fetch: async (url, init) => {
      const u = new URL(url);
      calls.push({ path: u.pathname, search: u.search, body: init.body ? JSON.parse(init.body) : null });
      return { status: 200, text: async () => JSON.stringify({ messages }) };
    },
  });
  await engage.inApp!.refresh(true);
  const events = async () => {
    await engage.flush(true);
    const sent = calls.flatMap((c) => (c.path === '/v1/graphql' ? (c.body.variables.input.events?.events ?? []) : c.path === '/v1/events' ? c.body.events : []));
    return sent.filter((e: any) => /^(inapp\.|bill\.)/.test(e.name)).map((e: any) => [e.name, e.props.message]);
  };
  return { engage, calls, events };
};

const styleOf = (n: Node) => n.props.style ?? {};
const button = (view: { all(match: (n: Node) => boolean): Node[] }, label: string) =>
  view.all((n) => n.type === 'Pressable' && n.props.accessibilityRole === 'button' && n.children.some((c) => typeof c !== 'string' && c.children.join('') === label))[0]!;

test('a navigation theme is read as it is, and what is declared comes first', () => {
  const env = rnLookEnv({ width: 360, height: 780, fontScale: 1, dark: true, rtl: false }, { theme });
  assert.equal(env.dark, false, 'the app theme decides the mode');
  assert.deepEqual(env.auto, { font: 'Inter', colors: { surface: '#FFF8F0', onSurface: '#2A1E12', primary: '#0B7A5A', outline: '#E5D5C3' } });
  const look = resolveLook(parseDesign(design)!, rnLookEnv({ width: 360, height: 780, fontScale: 1, dark: false, rtl: false }, { theme, design: { primary: '#AA0000', radius: 6 } }))!;
  assert.equal(look.colors.primary, '#AA0000');
  assert.equal(look.shape.card, 6);
  assert.equal(rowStacks(parseDesign(design)!.pages[0]!.blocks, { blocks: [2, 3], stacked: false }, look, 300), false);
  const long = parseDesign({ ...design, pages: [{ blocks: [{ type: 'button', label: 'Pay the whole bill today', actions, row: 1 }, { type: 'button', label: 'Remind me next week', actions, row: 1 }] }] })!;
  assert.equal(rowStacks(long.pages[0]!.blocks, { blocks: [0, 1], stacked: false }, look, 300), true);
  assert.equal(rnAppLook(false, {}), null);
  assert.deepEqual(rnAppLook(false, { theme })!.sources, { primary: 'auto', surface: 'auto', onSurface: 'auto', outline: 'auto', family: 'auto' });
});

test('an adaptive design is drawn in the app theme, aligned, with its row side by side, and taps are reported', async () => {
  const { engage, events, calls } = await rig([message('m1', design)]);
  const view = render(EngageInApp, { engage, theme, onAction: () => true });
  await view.settle();
  engage.track('promo.seen');
  await view.settle();
  const card = view.all((n) => n.props.accessibilityViewIsModal === true)[0]!;
  assert.equal(styleOf(card).backgroundColor, '#FFF8F0');
  assert.equal(styleOf(card).width, 328);
  assert.equal(styleOf(card).borderRadius, 16);
  assert.equal(styleOf(button(view, 'Pay')).backgroundColor, '#0B7A5A');
  assert.ok(styleOf(button(view, 'Pay')).minHeight >= 48);
  const texts = view.all((n) => n.type === 'Text');
  const due = texts.find((n) => n.children.join('') === 'Due on Friday.')!;
  assert.equal(styleOf(due).textAlign, 'right');
  assert.equal(styleOf(due).fontFamily, 'Inter');
  assert.equal(due.props.maxFontSizeMultiplier, 2);
  assert.equal(view.all((n) => styleOf(n).flexDirection === 'row' && n.children.length === 2).length, 1);
  assert.ok(view.all((n) => n.props.accessibilityLabel === 'Close').length === 1);
  button(view, 'Pay').props.onPress();
  await tick(20);
  await view.settle();
  assert.equal(view.all((n) => n.type === 'Modal').length, 0);
  assert.deepEqual(await events(), [['inapp.shown', 'm1'], ['inapp.clicked', 'm1'], ['bill.pay', 'm1']]);
  assert.equal(calls.filter((c) => c.path === '/v1/in-app').at(-1)!.search.includes('renderer=2'), true);
  view.unmount();
});

test('large text stacks the row, a sheet sits at the bottom and a wide screen makes it a dialog', async () => {
  const { engage } = await rig([message('m1', { ...design, layout: 'sheet' })]);
  device.fontScale = 1.5;
  const view = render(EngageInApp, { engage, theme });
  await view.settle();
  engage.track('promo.seen');
  await view.settle();
  const card = view.all((n) => n.props.accessibilityViewIsModal === true)[0]!;
  assert.equal(styleOf(card).borderTopLeftRadius, 16);
  assert.equal(view.all((n) => styleOf(n).flexDirection === 'column' && n.children.length === 2).length, 1);
  device.width = 1280;
  const wide = render(EngageInApp, { engage, theme });
  await wide.settle();
  engage.inApp!.dismissed(engage.inApp!.messages[0]!);
  engage.track('promo.seen');
  await wide.settle();
  assert.equal(wide.all((n) => n.props.accessibilityViewIsModal === true).map((n) => styleOf(n).borderRadius)[0], 16);
  view.unmount();
  wide.unmount();
});

const banner = (title: string, adapt = true) => ({ layout: 'banner', ...(adapt ? { adapt: 1 } : {}), pages: [{ blocks: [{ type: 'heading', text: title }, { type: 'button', label: 'Go', actions: [{ type: 'openScreen', route: '/cards' }] }] }] });
const slotted = (id: string, title: string, extra: Record<string, unknown> = {}, adapt = true) => message(id, banner(title, adapt), { slot: 'home_top', trigger: { event: 'app.opened' }, layout: 'banner', ...extra });

test('a slot draws by priority inside the layout, reports itself and hands over when closed', async () => {
  const { engage, calls, events } = await rig([slotted('low', 'Low', { priority: 1 }, false), slotted('high', 'High', { priority: 9 })]);
  const over = render(EngageInApp, { engage });
  await over.settle();
  engage.track('app.opened');
  await over.settle();
  assert.equal(over.all(() => true).length, 0, 'slot messages never show over the app');
  const view = render(EngageSlot, { engage, id: 'home_top', screen: 'Home', theme });
  assert.equal(view.all(() => true).length, 0);
  await view.settle();
  assert.ok(view.text().includes('High'));
  assert.equal(view.all((n) => n.type === 'Modal').length, 0);
  view.all((n) => typeof n.props.onLayout === 'function')[0]!.props.onLayout({ nativeEvent: { layout: { width: 328, height: 96 } } });
  await tick(700);
  const report = calls.find((c) => c.path === '/v1/slots')!.body;
  assert.deepEqual(report.slots, [{ id: 'home_top', screen: 'Home', width: 328, height: 96 }]);
  assert.equal(report.sdk, 'react-native');
  view.all((n) => n.props.accessibilityLabel === 'Close')[0]!.props.onPress();
  await view.settle();
  assert.ok(view.text().includes('Low'), 'the next one, saved without adapt, draws as a saved banner does');
  view.all((n) => n.props.accessibilityLabel === 'Close')[0]!.props.onPress();
  await view.settle();
  assert.equal(view.all((n) => n.type === 'Text').length, 0, 'empty takes no space');
  assert.deepEqual(await events(), [['inapp.shown', 'high'], ['inapp.dismissed', 'high'], ['inapp.shown', 'low'], ['inapp.dismissed', 'low']]);
  view.unmount();
  over.unmount();
});

test('the app look is reported from the theme, once it has settled', async () => {
  const { engage, calls } = await rig([], true);
  const view = render(EngageInApp, { engage, theme });
  await view.settle();
  await tick(2200);
  const look = calls.find((c) => c.path === '/v1/app-look')!.body;
  assert.equal(look.sdk, 'react-native');
  assert.equal(look.schemes.light.primary, '#0B7A5A');
  assert.equal(look.type.family, 'Inter');
  view.unmount();
});
