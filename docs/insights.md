# Behaviour insights

Insights show which screens people use, where they tap, what each screen says, where they get stuck and which errors they see, so you can find problems without asking anyone. Everything is masked on the device first.

## Turn it on

**Flutter.** Insights are off until you pass `InsightsConfig`. Add the navigator observer and wrap your app:

```dart
final engage = await FtEngage.init(
  publicKey: const String.fromEnvironment('ENGAGE_KEY'),
  endpoint: Uri.parse('https://engage-api-eeojamjqqa-ew.a.run.app'),
  insights: const InsightsConfig(),
);

MaterialApp(
  navigatorObservers: [engage.navigatorObserver],
  builder: (context, child) => EngageInsights(engage: engage, child: child!),
  routes: { '/': ..., '/signup': ... },
);
```

Name your routes. A screen is recorded under its route name, and a route with no name is ignored. Ids are cleaned for you: numbers, UUIDs, long hex strings and long mixed tokens in a route become `:id`.

**Web and React.** `autoTrack(engage)` from `@ft-engage/sdk/web` records route changes as screens, clicks with their text, clicks that hit nothing, uncaught errors and what is on the page. With no `screenName`, parts of a path that hold an email address or a long number become `:id`. Use `screenName` to group paths such as `/orders/123` into `/orders/:id`, and turn parts off with `screens`, `taps`, `errors` or `content: false`.

**React Native.** `trackNavigation(engage, state)` records React Navigation screens and `initEngage` reports crashes. Views are not read automatically: report what matters with `engage.content(...)` and `engage.tap(...)`.

**iOS.** `FtEngageUIKit.start(engage)` records each view controller, reads the screen every 1.5 seconds, and records taps and taps that hit nothing. SwiftUI screens are named with `engage.screen("Name")`.

**Android.** `FtEngageAndroid.start(...)` records each activity, reads the screen every 1.5 seconds, and records taps and taps that hit nothing. Compose screens are named with `engage.screen("Name")`.

## What is recorded

| Event | When | Properties |
|---|---|---|
| `screen.viewed` | a screen appears | `sid` (session), `from` (previous screen) |
| `ui.tap` | a quick tap that is not a drag | `x`, `y` (0 to 1 of the screen), `vw`, `vh` (screen size), `sid`, `so` and `ch` (scroll offset and page height in pixels, only on a screen that scrolls), `dead` (only when true), `target` (only if you named it), `label` and `role` (what was pressed, for example `Wallet` and `button`, only when it is safe to say) |
| `ui.rage_tap` | 3 taps within a second and 48 logical pixels, once until the taps pause | the same, plus `taps` |
| `ui.scroll_depth` | the person leaves a screen, the app goes to the background, or the app starts again after being killed | `sid`, `depth` (0 to 100, the deepest point reached), `recovered` (only when sent after a kill) |

A session is one run of the app with no gap of 30 minutes or more. Every event also carries the screen name in its `screen` field.

## What is never recorded

No field values, no screenshots and no pixels. Text on screen is sent only as masked words (see below), never what people type. A tap is a position as a fraction of the screen and nothing else. Typing in a text field is not captured, only that the field was tapped. The id of the person is whatever you gave `identify`, as with any other event.

Wrap anything private in `EngageSensitive` and taps inside it are dropped before they are queued. Everything also follows the SDK's consent: with `requireConsent: true` nothing is recorded until consent is granted.

## Dead taps

The rules below are the Flutter SDK's. The web, iOS and Android SDKs apply the same idea: a tap on nothing that handles touches is marked `dead`.


A tap is a candidate for dead when nothing under the finger looks like it handles touches: no button or ink response, no text field, no gesture detector with a tap or drag handler. Before reporting it the plugin waits 400 ms and checks whether anything happened: a new route, a scroll, a change of focus, or a new frame drawn. If so, it was not dead (a custom widget that reads raw touches and changes the screen is no longer reported). If the screen was already animating continuously when the person tapped, frames prove nothing, so only navigation, scrolling and focus can clear that tap.

This is much more precise than looking at the widget alone, but it is still a judgement. A custom widget that handles a touch without changing anything visible still counts as dead, so wrap it in `EngageTarget(id: 'map', interactive: true)`. The report is delayed by the 400 ms, and a tap in the last moments before the app closes can be lost.

The window can be changed with `EngageInsights(responseWindow: ...)`.

## Naming a part of the screen (Flutter)

```dart
EngageTarget(id: 'promo_banner', child: Banner())
```

Taps on it carry `target: promo_banner`. Use short ids that you are happy to see in the console and never put personal data in one.

## Limits and cost (Flutter)

- At most 300 taps are recorded per screen visit (`maxTapsPerScreen`).
- If the app is killed or crashes while someone is scrolling, the deepest point reached so far is kept on the device and sent the next time the app starts, with its original time. It is saved when it grows by 10 points, so up to 10 points of the last stretch can be missing.
- `sampleRate: 0.25` records a quarter of sessions, chosen once per session. Counts then describe the sampled sessions only.
- Each part can be turned off with `screens`, `taps` or `scroll`.
- Everything travels as ordinary events, in the same batches as the rest.

## What is on screen

Every app SDK sends the same `screen.changed` event, so the console reads all platforms alike. On iOS and Android the screen is read every 1.5 seconds, on the web on each route and every few seconds, in React Native when you call `engage.content`.


While a screen is open, the SDK reads it about every 1.5 seconds and sends `screen.changed` only when it meaningfully changes: a new title, different buttons, a field being filled, an error appearing or a dialog opening. Properties: `title`, `texts`, `buttons`, `fields`, `errors`, `dialog` and counts. Each new visible error is also sent once as `ui.error_shown` with `where` (`field`, `dialog`, `snackbar`, `banner` or `inline`), `field` and `message`.

Uncaught errors are sent as `app.error` with `type`, `message`, `frames`, `signature`, `fatal` and `trail`, the last steps the person took, such as `/topUpAmount > tap Continue > saw Enter an amount`. Your existing error handlers still run.

Read the current screen yourself with `readScreen()`.
