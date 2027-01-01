# @ft-engage/react-native

FT.Engage for React Native. It follows the shared [SDK protocol](../../docs/PROTOCOL.md).

```bash
npm install @ft-engage/react-native @react-native-async-storage/async-storage
```

```tsx
import { initEngage, trackNavigation } from '@ft-engage/react-native';

const { engage } = await initEngage({ publicKey: 'pk_test_...', endpoint: 'https://engage-api-eeojamjqqa-ew.a.run.app', appVersion: '1.0.0' });

<NavigationContainer
  ref={navigationRef}
  onReady={() => trackNavigation(engage, navigationRef.getRootState())}
  onStateChange={() => trackNavigation(engage, navigationRef.getRootState())}
>
```

`initEngage` keeps the event queue in AsyncStorage, flushes when the app goes to the background, reports crashes and uncaught errors with the trail of what the person did (your existing crash handler still runs), and reads the deep link that opened the app for UTM tags and ad click ids. Report what is on a screen with `engage.content({ title, texts, buttons, fields, errors })` and taps with `engage.tap({ x, y, label })`. Text is masked on the device.

## Where installs came from

On the first launch the SDK reads the Google Play install referrer on Android, or the Apple Search Ads token on iOS 14.3 and later, and reports it once, so installs from FT.Engage tracking links and Search Ads count toward the right campaign. Neither needs a permission prompt. Turn it off with `installSource: false` in `initEngage`.

## What was bought

Add a `sku` property to the event that carries the revenue, with the same code the product has in your catalogue. FT.Engage then shows which products sell, which are bought together and how demand is moving. See [the `sku` convention](../../docs/event-naming.md#what-was-bought-sku).

```tsx
engage.track('purchase.completed', { sku: 'data-5gb' }, { revenue: { amount: 250000, currency: 'NGN' } });
```

## Chat

```tsx
const { snapshot, send, sendMedia, talkToPerson, end, rate } = useChat(engage, 'ck_live_…');
```

`snapshot` has the messages (with ticks and replies), typing, the agent and the ended or paused state. The live connection is open only while the app is in front.

**Colours, reps and notifications (0.26).** `snapshot.theme.colors` has the console's palette for light and dark; `conversation.agentAvatarUrl` and `message.authorAvatarUrl` are rep photos; `setNotifications(on)` from `useChat` is the customer's chat notification switch. To open your chat screen when someone taps a reply notification:

```ts
trackPush(engage, messaging(), { onChat: (conversationId) => navigation.navigate('Chat') })
```

**Messenger (0.41).** `<EngageMessenger chat={chat} />` shows chats, calls, updates and help in one place, and `EngageScreenShare` handles sharing the screen. It needs a server with the messenger endpoints. Pass `copy` (your clipboard) to offer Copy on a message, and `insets` so the keyboard and the header sit clear of the screen edges.

## In-app messages (0.27)

```tsx
<EngageInApp
  engage={engage}
  onAction={(action) => {
    if (action.type === 'openScreen') { navigation.navigate(action.route!, action.params); return true; }
    return false; // links open on their own
  }}
  onCopy={(text) => Clipboard.setString(text)}
  onCustom={({ custom, tap, close }) => setMySurvey({ custom, tap, close })} // layout "custom" only
/>
```

Cards, banners, sheets, full screens, carousels and image areas with buttons, drawn with React Native components. A banner floats over your app and lets touches through around it. `onAction` gets `openScreen`, `openUrl`, `deepLink`, `openChat` and `pushPermission` (return `true` when handled); the SDK handles `close`, `page`, `track` and `copy`. React Native has no clipboard of its own, so pass `onCopy`. Tell the console which screens you have: `initEngage({ …, screens: [{ route: '/cards', name: 'Cards' }] })`, or `engage.registerScreens([...])`. `app.opened` is reported at every session start and when the app returns to the front.

### Messages that match your app

A message set to match your app takes the theme you give it. A React Navigation theme is accepted as it is:

```tsx
<EngageInApp engage={engage} theme={navigationTheme} insets={useSafeAreaInsets()} />
```

`design={{ primary: '#0B7A5A', radius: 12, font: 'Inter', dark: { primary: '#7BD8C0' } }}` says what a theme does not, and wins over it; a colour set on the campaign wins over both. Without `insets`, adaptive messages keep a fixed margin clear of the status bar and home indicator.

So the console can preview messages in your look, those colours, font names, sizes and corner shapes are sent when they change, at most once a day. Never text size or other settings of the person, the screen size or anything on screen. `shareDesign: false` turns it off; messages still match.

### Slots

A slot is a place inside your screen that the console fills with a banner or a carousel:

```tsx
<EngageSlot engage={engage} id="home_top" screen="Home" theme={navigationTheme} />
```

An empty slot takes no height (a container with `gap` still counts it as a child). What was fetched before shows at once, also offline. The highest priority message wins; when the person closes it, it stays closed and the next one takes the slot. Give it the same `onAction`, `onCopy` and `theme` as `EngageInApp`.

## Deep links, also after an install

```tsx
const { engage } = await initEngage({ publicKey, endpoint, autoLinks: true });

useDeepLink((l) => navigation.navigate(l.route ?? 'Home', l.params));
```

`autoLinks` reports every `https` link that opens the app. Leave it off and call `engage.handleLink(url)` to choose which. `useDeepLink` also delivers the link that led to the install, once, with `l.deferred === true`. On an iPhone with no Search Ads token the match is by network and OS version, so check `l.confidence === 'probable'` before doing anything sensitive; turn it off with `probableMatching: false`.

## Report issues

```ts
await engage.reportIssue('sign_in_failed', { code: 'wrong_credentials', screen: 'SignIn', requestId, attemptedEmail: email });
```

The same call as the web client, kept in AsyncStorage while offline. See [issues](../../docs/issues.md).
