# In-app messages

Every SDK draws in-app messages from 0.16.0: Flutter, the web and React, React Native, iOS and Android. They all decide when to show a message in exactly the same way, checked against one shared set of cases in `packages/contracts/fixtures/conformance/in_app.json`, and they all follow the console's drag-and-drop editor: the message sits at the top, middle or bottom, and its image, title, text and button appear in the order you set.

Cards and banners shown inside your app when someone does something, written and published in the FT.Engage console under In-app. Nothing ships in your app binary: you publish a message and devices pick it up.

## Set up

In-app messages are on by default. Put `EngageInApp` in `MaterialApp.builder` so it sits above every screen, and route the button's link yourself:

```dart
MaterialApp(
  builder: (context, child) => EngageInApp(
    engage: engage,
    onAction: (link) => router.go(link.path),
    child: child!,
  ),
);
```

Pass `inAppMessages: false` to `FtEngage.init` to turn them off. Pass `style: InAppStyle(...)` to `EngageInApp` to match your colors.

### Web and React

`autoTrack` draws messages for you, in a shadow root so your page's styles and the card's never mix. Without `autoTrack`, or in React:

```ts
import { mountInApp } from '@ft-engage/sdk/web';

useEffect(() => mountInApp(engage, { style: { accent: '#0a7' } }), [engage]);
```

Pass `inApp: false` to `FtEngage.init` to turn them off, or `autoTrack(engage, { inApp: false })` to draw them yourself from `engage.inApp.subscribe(...)`.

### React Native

```tsx
import { EngageInApp } from '@ft-engage/react-native';

<NavigationContainer>{/* your screens */}</NavigationContainer>
<EngageInApp engage={engage} style={{ accent: '#0a7' }} />
```

Links open with `Linking.openURL`, or pass `onOpenUrl` to route them yourself.

### iOS

```swift
FtEngageInApp.attach(engage, style: InAppStyle(accent: .systemGreen))
// or in SwiftUI
ContentView().engageInApp(engage)
```

### Android

```kotlin
FtEngageInApp.attach(engage, application, InAppStyle(accent = Color.parseColor("#00AA77")))
```

The card is drawn over the current activity, so it works with Views and Jetpack Compose alike. Set `inAppMessages = false` in `EngageConfig` to turn them off.

### Replies to issues

A reply to a problem the person reported (see [issues](issues.md)) comes in the feed marked `direct` and is shown as soon as it arrives, once, on every platform.

## How a message is chosen

- The SDK fetches the live messages for this install at start and when the app returns to the foreground, at most every five minutes, and keeps them on the device. A message that was fetched once still shows offline.
- The server only sends messages whose segment includes this install.
- When your app tracks an event that matches a message's trigger (and its screen, if one is set), the message appears after its delay.
- One message is on screen at a time. The person sees a message at most `maxShows` times, with at least `minHoursBetween` hours between showings. These counts are kept on the device.

## What is reported

| Event | When |
|---|---|
| `inapp.shown` | The message appeared. |
| `inapp.clicked` | The person tapped the button. Its link goes to `onAction`. |
| `inapp.dismissed` | The person closed it, or tapped outside a card. |

Each carries `message`, the id of the message. The console counts each person once per message. Like every event, these follow `setConsent`: with `requireConsent: true` and no consent, nothing is fetched or shown.

## Notes

- The link must be `https://` or your app's scheme. The SDK hands it to you and never opens it itself.
- A custom `Transport` must also implement `ReadTransport` for messages to be fetched. The built-in `HttpTransport` does.
- `engage.inApp` is the `InAppEngine` if you want to show messages your own way: listen to `due`, and call `shown`, `clicked` or `dismissed`.
