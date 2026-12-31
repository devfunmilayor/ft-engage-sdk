# ft_engage_flutter

Flutter plugin for FT.Engage. It stores state in encrypted Hive CE boxes, tracks app lifecycle events, registers the device and reports push permission state.

```dart
final engage = await FtEngage.init(
  publicKey: 'pk_live_...',
  endpoint: Uri.parse('https://engage-api-eeojamjqqa-ew.a.run.app'),
);
await engage.identify('user_1001');
await engage.track('signup.completed', props: {'plan': 'free'});
```

Built on `ft_engage_core`. See the repository docs for the API reference and privacy notes.

## In-app messages that match your app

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

## Slots

A slot is a place inside your own screens that the console fills with a banner or a carousel:

```dart
EngageSlot(engage: engage, id: 'home_top')
```

The highest priority message fills it, without a trigger or show limit, and it never appears over your app. An empty slot takes no space, a closed message stays closed, and a message fetched earlier is there on the first frame. Buttons use the `onEngageAction` of your `EngageInApp`, or the one you pass. The slot's id, screen and size are reported so the console can offer it. See [in-app messages](https://github.com/devfunmilayor/ft-engage-sdk/blob/main/docs/in-app.md#slots).

## What was bought

Add a `sku` property to the event that carries the revenue, with the same code the product has in your catalogue. FT.Engage then shows which products sell, which are bought together and how demand is moving. See [the `sku` convention](../../docs/event-naming.md#what-was-bought-sku).

```dart
await engage.track('purchase.completed', props: {'sku': 'data-5gb'}, revenue: const Revenue(250000, 'NGN'));
```

## Chat

Chat has its own key (`ck_…`, from Support, Settings, Chat in the console) and a ready-made screen: replies, photos, voice notes, read ticks and typing, offline sending, locked endings and an animated rating.

```dart
final chat = await engage.chat('ck_live_…');
EngageChatScreen.open(context, chat);
```

The plugin also reports screenshots and screen recordings of the chat (iOS, Android 14+ and 15+) and can block them on Android.

**Colours, reps and notifications (0.26).** The screen takes its colours from the console's palette (Support → Settings → Chat), in light and dark mode. In a chat with a person the header shows the rep's photo and name; while the AI answers it shows an "AI assistant" badge. Customers turn chat notifications on or off from the chat menu. To open the chat when someone taps a reply notification, pass `onChat` to the push tracker from `ft_engage_firebase`:

```dart
PushTracker(track: engage.track, onChat: (_) => EngageChatScreen.open(navigatorKey.currentContext!, chat))
```

`EngageMessenger` is the full messenger: chats, calls, updates and help in one place, with a short walkthrough and screen sharing. It follows what the console turns on.

```dart
EngageMessenger.open(context, chat);
```

Voice calls are an optional add-on. Add `ft_engage_calls` and pass `calls: engageCallAudio`. Help appears when you pass your own `help` source, and `topics` asks what a new chat is about.

## Where installs came from

On the first launch the SDK reads the Google Play install referrer on Android, or the Apple Search Ads token on iOS 14.3 and later, and reports it once, so installs from FT.Engage tracking links and Search Ads count toward the right campaign. Neither needs a permission prompt. Turn it off with `installSource: false`.

## Deep links, also after an install

Tell FT.Engage when a link opens the app and send the person where it leads. With `app_links` and `go_router`:

```dart
final links = AppLinks();
links.uriLinkStream.listen(engage.handleLink);
engage.onDeepLink((l) => router.go(l.route ?? '/', extra: l.params));
```

`onDeepLink` also delivers the link that led to the install, once, with `l.deferred == true`. On an iPhone with no Search Ads token the match is by network and OS version, so check `l.confidence == 'probable'` before doing anything sensitive. Each link is delivered once, a link that arrives before you listen waits, and `engage.deepLinks` is the same as a stream. Turn the iPhone match off with `FtEngage.init(probableMatching: false)`.

## Report issues

```dart
await engage.reportIssue(IssueKind.signInFailed, code: 'wrong_credentials', httpStatus: 401, requestId: requestId, attemptedEmail: email);
```

Records a problem the person just hit and, when they are known in your project, reaches them within a minute by push, in-app message or email; the reply is fetched at once and shown by `EngageInApp`. Never pass a password. Errors shown on sign in, payment and verification screens become issues on their own. See [issues](https://github.com/devfunmilayor/ft-engage-sdk/blob/main/docs/issues.md).

## Other platforms

FT.Engage also has SDKs for the web and React (`@ft-engage/sdk`), React Native (`@ft-engage/react-native`), native iOS (Swift) and native Android (Kotlin), and server libraries for Node.js, Python, Go and PHP, all on one protocol. See the [repository README](https://github.com/devfunmilayor/ft-engage-sdk#pick-your-platform).

## App id

Each install tells FT.Engage which app it belongs to, so the console can show it. The SDK reads the Android package name or the iOS bundle id by itself. Set `appId` in `FtEngage.init` to use your own name instead (letters, digits, dots, dashes and underscores, up to 150).
