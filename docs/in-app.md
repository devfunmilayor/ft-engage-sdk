# In-app messages

Cards, banners, sheets, full screens, carousels and tappable pictures shown inside your app when someone does something. You design and publish them in the FT.Engage console under In-app. Nothing ships in your app binary: you publish a message and devices pick it up.

Every SDK draws them the same way (Flutter, the web and React, React Native, iOS and Android) and decides when to show one by the same rules, checked against one shared set of cases in `packages/contracts/fixtures/conformance/in_app.json`.

The Unity package decides when to show a message and hands your game the data to draw; it is sent the plain card and has not been run inside Unity. See [its README](../packages/unity/README.md).

**Version 2 needs SDK 0.27.0 or later.** Older apps keep working: the server sends them a plain card (title, text, one button) instead of the design, and the "App opened" trigger as the event they send.

## What a message can be

- **Layouts:** card, banner (top or bottom), bottom sheet, full screen, carousel of up to 5 pages, one picture with up to 4 tappable areas, or a custom message your app draws.
- **Blocks:** heading, text, picture, buttons (up to 3, primary, secondary or text), divider, spacer, a star or emoji rating, a countdown, and a promo code with a copy button.
- **Style:** your brand kit by default, with per-message colours, corner radius, overlay, tap-outside-to-close, close button and animation. Light and dark mode both work.
- **Delivery:** a segment, a trigger event (default "App opened") and an optional screen, a delay, how often it may show, a start and end, a priority, a goal and a held-back group to measure the lift.

When several messages match, the highest priority shows first and ties go to the most recently updated. Only one is on screen at a time.

## Where a button goes

Each button has an ordered list of actions. An action is one of:

| Action | What it does |
|---|---|
| `openScreen` | Opens a screen of your app, with parameters such as `{id: 'gold'}`. |
| `openUrl` | Opens a web page. |
| `deepLink` | Opens a link with your app's scheme or another app's. |
| `pushPermission` | Asks for notification permission. |
| `openChat` | Opens the support chat. |
| `track` | Sends an event you name. |
| `copy` | Copies text, such as a promo code. |
| `page` | Turns to a page of a carousel. |
| `close` | Closes the message. |

The SDK does `close`, `track`, `copy` and `page` itself. The others go to your `onAction` handler first. Return that you handled it, or the SDK falls back (opening web links in the browser, `deepLink` through the system). `javascript:`, `data:`, `vbscript:` and `file:` addresses are never opened.

## Tell FT.Engage which screens your app has

So the console can offer a list of destinations instead of a typed address, register your screens once at start:

```dart
engage.registerScreens([
  EngageScreen(route: '/cards', name: 'Cards'),
  EngageScreen(route: '/transfer/:id', name: 'Transfer'),
]);
```

```ts
engage.registerScreens([{ route: '/cards', name: 'Cards' }, { route: '/transfer/:id', name: 'Transfer' }]);
```

```swift
engage.registerScreens([EngageScreen(route: "/cards", name: "Cards")])
```

```kotlin
engage.registerScreens(listOf(EngageScreen("/cards", "Cards")))
```

`:id` parts become parameters in the console. An unchanged list is not sent again for a week, and a failed send is kept and retried. Until you register, the console also offers the screens people have visited.

## Set up

In-app messages are on by default. Pass `inAppMessages: false` to `FtEngage.init` to turn them off.

### Flutter

Put `EngageInApp` in `MaterialApp.builder` so it sits above every screen:

```dart
MaterialApp(
  builder: (context, child) => EngageInApp(
    engage: engage,
    onEngageAction: (action) async {
      if (action.type == EngageActionType.openScreen) {
        router.go(action.route!);
        return true;
      }
      return false;
    },
    onCustom: (message) => showMyOwnCard(message),
    child: child!,
  ),
);
```

`onAction(Uri)` still works but is deprecated: screens arrive as `Uri.parse('/route')`. Pass `style: InAppStyle(...)` to match your colours when a message has none.

#### Messages that match your app

A message set to match your app takes your `Theme` (or `CupertinoTheme`): colours, light or dark, font, and the card and button shapes you have set. A standard theme needs no code. Where `Theme` is not enough, say so once:

```dart
EngageInApp(
  engage: engage,
  design: const EngageDesign(primary: Color(0xFF0B7A5A), radius: 12),
  child: child!,
)
```

`EngageDesign(dark: EngageDesignColors(primary: ...))` gives a different colour in dark mode. A colour set on the campaign wins, then `design`, then `style: InAppStyle(...)`, then your theme. These messages also fit the window (phone, tablet, split screen, landscape), follow right-to-left and reduced motion, grow with text up to 200% and correct weak contrast. Messages saved without this setting look as they did before.

So the console can preview messages in your app's look, `EngageInApp` sends those theme colours, font names, sizes and corner shapes when they change, at most once a day. It never sends text size, contrast or other settings of the person, the window size or anything on screen. Turn it off with `FtEngage.init(shareDesign: false)`; messages still match your app.

### Web and React

`autoTrack` draws messages in a shadow root, so your page's styles and the card's never mix:

```ts
import { autoTrack } from '@ft-engage/sdk/web';

autoTrack(engage, { inAppOptions: { onAction: (a) => a.type === 'openScreen' && router.push(a.route!), style: { accent: '#0a7' } } });
```

Without `autoTrack`, call `mountInApp(engage, { onAction })`, or in React put `<EngageInApp />` from `@ft-engage/sdk/react` near the root. Pass `inApp: false` to `FtEngage.init` to turn them off.

A message set to match your app takes the page's background, text, font and light or dark, and your brand from CSS variables such as `--engage-primary` or from `design`. See the [web README](../packages/js/README.md#messages-that-match-your-site).

### React Native

```tsx
<NavigationContainer>{/* your screens */}</NavigationContainer>
<EngageInApp engage={engage} onAction={(a) => a.type === 'openScreen' && navigation.navigate(a.route)} />
```

Banners float without blocking touches on the app underneath.

A message set to match your app takes the `theme` you pass (a React Navigation theme works as it is) and `design`. See the [React Native README](../packages/react-native/README.md#messages-that-match-your-app).

### iOS

```swift
FtEngageInApp.attach(engage, style: InAppStyle(accent: .systemGreen), onAction: { action in
    if case .openScreen(let route, _) = action { router.open(route); return true }
    return false
})
// or in SwiftUI
ContentView().engageInApp(engage, onAction: { action in /* ... */ false })
```

A message set to match your app takes the window's tint, the system colours, light or dark and Dynamic Type, and `EngageDesign` for the rest. See the [iOS README](../packages/ios/README.md#messages-that-match-your-app-unreleased).

### Android

```kotlin
FtEngageInApp.attach(engage, application, onAction = { action ->
    if (action is EngageAction.OpenScreen) { navigate(action.route); true } else false
})
```

The card is drawn over the current activity, so it works with Views and Jetpack Compose alike.

A message set to match your app takes your activity theme's colours and font, light or dark and the text size, and `EngageDesign` for what a theme cannot say, such as a Compose theme. See the [Android README](../packages/android/README.md#messages-that-match-your-app-unreleased).

### Custom messages

For a layout of your own, choose Custom in the console and add your own fields. Your `onCustom` handler gets them and draws the message. Impressions and taps are still counted: call `customClicked(id)` and `customDismissed(id)` (or the platform's equivalent).

### Replies to issues

A reply to a problem the person reported (see [issues](issues.md)) comes in the feed marked `direct` and is shown as soon as it arrives, once, on every platform.

## Slots

A slot is a place inside your own screens, such as a home banner or a row of offers, that the console fills with a banner or a carousel. The Flutter, web, React, React Native, iOS and Android packages draw slots; Unity does not yet.

```dart
EngageSlot(engage: engage, id: 'home_top')                             // Flutter
```

```ts
mountSlot(engage, document.getElementById('home-top')!, 'home_top');   // web
```

```tsx
<EngageSlot engage={engage} id="home_top" />                           // React and React Native
```

```swift
EngageSlot(engage, id: "home_top")                                     // SwiftUI; EngageSlotView for UIKit
```

```kotlin
EngageSlotView(context, engage, "home_top")                            // Android; wrap in AndroidView for Compose
```

In Flutter the slot takes the `onEngageAction`, `style` and `design` of the `EngageInApp` above it, or its own. Without a handler, a button that opens a screen or a link does nothing but close the message.

- The id is up to 40 lower-case letters, numbers and underscores, starting with a letter. The app reports up to 20 of the slots it has shown, with their screen and size, so the console can offer them.
- The highest priority message fills the slot; ties go to the most recently updated. A slot message has no trigger or show limit and never appears over the app.
- Closing it hides that message for good and the next one takes the slot. Held-back people are passed over and reported once as `inapp.held`.
- `inapp.shown` is sent once per session for each message, when it comes into view on Flutter, the web, iOS and Android and when it is drawn in React Native.
- An empty slot takes no space. A message fetched earlier shows at once, also offline (a picture in it needs the network or the platform's own cache; Flutter keeps none between runs). It cannot expire on a device that stays offline.

## How a message is chosen

- The SDK fetches the live messages for this install at start and when the app returns to the foreground, at most every five minutes, and keeps them on the device. A message fetched once still shows offline.
- The server only sends messages whose segment includes this install and whose start and end include now.
- Every SDK reports `app.opened` when a session starts and when the app comes back to the foreground. It is the default trigger. Before 0.27, only Flutter sent it.
- When your app tracks an event that matches a message's trigger (and its screen, if one is set), the message appears after its delay.
- The person sees a message at most `maxShows` times, with at least `minHoursBetween` hours between showings. These counts are kept on the device.
- A message in the held-back group is never shown. The SDK reports `inapp.held` once for it, so the console can compare the two groups against the goal.

## Attention limits and calm mode

The console can set a daily pop-up limit, name screens where nothing shows, and hold promotions after a failed
payment or during an open support case. The device keeps these, also offline:

- The limit counts pop-ups shown in any 24 hours, across all messages. Slots and messages marked as not a promotion
  are not counted.
- A marked screen shows no pop-up and no slot. A pop-up already up is taken down when the person reaches one. A
  message your app draws itself is not taken down.
- After a `payment.failed`, `payment_failed` or `checkout.payment_failed` event, or a reported payment issue,
  promotions wait until a `payment.succeeded`, `payment.completed`, `payment_succeeded` or `checkout.completed`
  event, or for the hours set in the console.

Your app can mark screens too, using the names it reports as screens:

| SDK | Mark screens |
|---|---|
| Flutter | `engage.inApp?.sensitiveScreens = {'otp', 'pin'};` |
| Web, React Native | `if (engage.inApp) engage.inApp.sensitiveScreens = ['otp', 'pin'];` |
| Android | `engage.inApp?.sensitiveScreens = setOf("otp", "pin")` |
| iOS | `engage.inApp?.setSensitiveScreens(["otp", "pin"])` |

## What is reported

| Event | When |
|---|---|
| `inapp.shown` | The message appeared. |
| `inapp.clicked` | The person tapped a button or a tappable area. |
| `inapp.dismissed` | The person closed it, tapped outside, or tapped a button that only closes it. |
| `inapp.held` | The person was in the held-back group, so nothing was shown. |

Each carries `message`, the id of the message. The console counts each person once per message. Like every event, these follow `setConsent`: with `requireConsent: true` and no consent, nothing is fetched or shown.

## Notes

- A custom `Transport` must also implement `ReadTransport` for messages to be fetched. The built-in `HttpTransport` does.
- `engage.inApp` is the `InAppEngine` if you want to show messages your own way: listen to `due`, and call `shown`, `clicked` or `dismissed`.
