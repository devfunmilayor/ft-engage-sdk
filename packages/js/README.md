# @ft-engage/sdk

FT.Engage for the web, and the core of `@ft-engage/react-native`. It follows the shared [SDK protocol](../../docs/PROTOCOL.md).

```bash
npm install @ft-engage/sdk
```

```ts
import { FtEngage, browserStorage } from '@ft-engage/sdk';
import { autoTrack } from '@ft-engage/sdk/web';

const engage = await FtEngage.init({
  publicKey: 'pk_test_...',
  endpoint: 'https://engage-api-eeojamjqqa-ew.a.run.app',
  platform: 'web',
  appVersion: '1.0.0',
  storage: browserStorage(),
});
autoTrack(engage);

await engage.identify('user_1001', { email: 'ada@example.com' });
engage.track('transfer.sent', { method: 'bank' });
```

`autoTrack` records route changes as screens, clicks with their button or link text (and clicks that hit nothing), uncaught errors and promise rejections, the link that opened the page (UTM tags and Meta, TikTok, Snapchat, Google, X and LinkedIn click ids), and what is on the page in words: the heading, text, buttons, form fields (filled or not, never their values), alerts and dialogs. Names the SDK recognises, emails, amounts of money and runs of four or more digits are masked before anything leaves the browser. A project can also switch on stricter masking in the console, which drops street addresses and covers every capitalised word that is not a common interface word. Add `data-engage-sensitive` to any element to keep it out entirely. Turn parts off with `autoTrack(engage, { content: false, taps: false })`.

## What was bought

Add a `sku` property to the event that carries the revenue, with the same code the product has in your catalogue. FT.Engage then shows which products sell, which are bought together and how demand is moving. See [the `sku` convention](../../docs/event-naming.md#what-was-bought-sku).

```ts
engage.track('purchase.completed', { sku: 'data-5gb' }, { revenue: { amount: 250000, currency: 'NGN' } });
```

## React

React apps on the web (React Router, Vite, Create React App, Next.js) use this package. `@ft-engage/react-native` is only for React Native.

```ts
// engage.ts
import { FtEngage, browserStorage } from '@ft-engage/sdk';

export const engageReady = FtEngage.init({
  publicKey: 'pk_test_...',
  endpoint: 'https://engage-api-eeojamjqqa-ew.a.run.app',
  platform: 'web',
  appVersion: '1.0.0',
  storage: browserStorage(),
});
```

```tsx
// App.tsx
import { useEffect } from 'react';
import { autoTrack } from '@ft-engage/sdk/web';
import { engageReady } from './engage';

export function App() {
  useEffect(() => {
    let stop = () => {};
    let gone = false;
    void engageReady.then((engage) => {
      if (!gone) stop = autoTrack(engage, { screenName: (l) => l.pathname.replace(/\/\d+/g, '/:id') });
    });
    return () => {
      gone = true;
      stop();
    };
  }, []);
  return <Routes>{/* your routes */}</Routes>;
}
```

```ts
// after sign in, or anywhere you want an event
const engage = await engageReady;
await engage.identify(user.id, { email: user.email });
engage.track('order.placed', { items: 3 });
```

- Route changes are picked up from the browser history, so React Router and the Next.js router need nothing extra.
- `screenName` groups pages such as `/orders/123` and `/orders/456` into one screen, `/orders/:id`. Leave it out to use the path, with email addresses and numbers of seven or more digits replaced by `:id`.
- `autoTrack` returns a function that stops it, so the effect cleans up and React's development mode does not attach it twice.
- Next.js: start it in a `'use client'` component inside `useEffect`. It needs `window`, so it cannot run while the page renders on the server.

## Chat

```js
import { startChatWidget } from '@ft-engage/sdk/web';

startChatWidget({ chatKey: 'ck_live_…', endpoint: 'https://api.example.com', liveEndpoint: 'wss://live.example.com/v1/graphql/ws' });
```

A launcher and panel in a shadow root, with replies, photos, voice notes, read ticks, typing and offline sending kept in localStorage. To draw your own, `const chat = await engage.chat('ck_live_…')` and `chat.subscribe(render)`.

**Colours, reps and notifications (0.26).** The widget takes every colour from the console's palette, in light and dark mode. In a chat with a person the header shows the rep's photo and name; while the AI answers, an "AI assistant" badge. The ⋮ menu has a "Chat notifications" switch (`chat.setNotifications(on)` in your own screen).

### Messenger

```ts
import { startMessenger } from '@ft-engage/sdk/web';

startMessenger({ chatKey: 'ck_live_…', endpoint: 'https://api.example.com', liveEndpoint: 'wss://live.example.com/v1/graphql/ws' });
```

It takes the same options as the chat widget, plus `help` (your article source) and `onOpenUpdate`. Voice calls and live updates need `liveEndpoint`. Screen sharing is not available on the web: a request from the team is declined with a note to the customer.

## In-app messages (0.27)

`autoTrack(engage)` draws the messages you build in the console: cards, banners, sheets, full screens, carousels and image areas with buttons. Tell it what your buttons should do:

```js
autoTrack(engage, {
  inAppOptions: {
    onAction: (action) => {
      if (action.type === 'openScreen') { router.push(fillRoute(action.route, action.params)); return true; } // fillRoute from '@ft-engage/sdk'
      return false; // links open on their own
    },
    onCustom: ({ custom, tap, close }) => drawMySurvey(custom, tap, close), // layout "custom" only
  },
});
```

- `onAction` gets `openScreen`, `openUrl`, `deepLink`, `openChat` and `pushPermission`; return `true` when you handled it. The SDK itself handles `close`, `page`, `track` and `copy`. Script and data links never open. `fillRoute(route, params)` turns `/transfer/:id` and `{ id: '7' }` into `/transfer/7`.
- `engage.registerScreens([{ route: '/cards', name: 'Cards' }, { route: '/transfer/:id', name: 'Transfer' }])` tells the console which screens your app can open, so buttons pick a real destination. Call it at start; it sends once per list and fails quietly offline.
- `app.opened` is reported at every session start and whenever the tab comes back, so the console's default trigger works.
- Esc closes, Tab stays inside dialogs, arrow keys and swipes turn carousel pages, and animations stop under "reduce motion". Pass `style` in `inAppOptions` to match your brand.

### Messages that match your site

A message set to match your app takes your page's background, text colour, font and light or dark by itself. Your brand colour and shapes are one line of CSS:

```css
:root { --engage-primary: var(--brand); --engage-radius: 12px; }
```

The others are `--engage-on-primary`, `--engage-surface`, `--engage-on-surface`, `--engage-muted`, `--engage-outline`, `--engage-button-radius`, `--engage-button-height`, `--engage-font`, `--engage-heading-font`, `--engage-base-size` and `--engage-space`. They follow your own theme switch. In code, `inAppOptions: { design: { primary: '#0B7A5A', dark: { primary: '#7BD8C0' } } }` does the same and wins over CSS. A colour set on the campaign wins over both.

So the console can preview messages in your look, these colours, font names, sizes and corner shapes are sent when they change, at most once a day. Never text size, contrast or other settings of the person, the window size or anything on the page. `shareDesign: false` turns it off; messages still match.

### Slots

A slot is a place inside your page that the console fills with a banner or a carousel. One line each, with an id of lower-case letters, numbers and underscores:

```ts
import { mountSlot } from '@ft-engage/sdk/web';

const stop = mountSlot(engage, document.getElementById('home-top')!, 'home_top', { screen: 'Home' });
```

In React:

```tsx
import { EngageInApp, EngageSlot } from '@ft-engage/sdk/react';

<EngageInApp engage={engage} />            {/* only if autoTrack is not drawing messages */}
<EngageSlot engage={engage} id="home_top" />
```

An empty slot takes no space. What was fetched before shows at once, also offline. The highest priority message wins; when the person closes it, it stays closed and the next one takes the slot. The console lists a slot once your app has shown it.

## Deep links

```ts
const engage = await FtEngage.init({ ..., linkDomains: ['go.acme.com'] });
engage.onDeepLink((l) => router.push(l.route ?? '/'));
```

With `linkDomains`, `autoTrack` reports the page you opened when its host is on the list. Otherwise call `engage.handleLink(location.href)` yourself. Only `https` links count, each link is delivered once, and a link that arrives before you listen waits.

## Report issues

```ts
await engage.reportIssue('sign_in_failed', { code: 'wrong_credentials', httpStatus: 401, requestId, attemptedEmail: email });
```

Records a problem the person just hit and, when they are known in your project, reaches them within a minute. Never pass a password. See [issues](../../docs/issues.md).

## App id

Each install tells FT.Engage which app it belongs to, so the console can show it. In the browser this is the site's hostname. Set `appId` in the config to use your own name instead (letters, digits, dots, dashes and underscores, up to 150). Setting `appId` also restricts what a key may be used from, if you turned that on for the key.
