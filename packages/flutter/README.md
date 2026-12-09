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

## Where installs came from

On the first launch the SDK reads the Google Play install referrer on Android, or the Apple Search Ads token on iOS 14.3 and later, and reports it once, so installs from FT.Engage tracking links and Search Ads count toward the right campaign. Neither needs a permission prompt. Turn it off with `installSource: false`.

## Report issues

```dart
await engage.reportIssue(IssueKind.signInFailed, code: 'wrong_credentials', httpStatus: 401, requestId: requestId, attemptedEmail: email);
```

Records a problem the person just hit and, when they are known in your project, reaches them within a minute by push, in-app message or email; the reply is fetched at once and shown by `EngageInApp`. Never pass a password. Errors shown on sign in, payment and verification screens become issues on their own. See [issues](https://github.com/devfunmilayor/ft-engage-sdk/blob/main/docs/issues.md).

## Other platforms

FT.Engage also has SDKs for the web and React (`@ft-engage/sdk`), React Native (`@ft-engage/react-native`), native iOS (Swift) and native Android (Kotlin), and server libraries for Node.js, Python, Go and PHP, all on one protocol. See the [repository README](https://github.com/devfunmilayor/ft-engage-sdk#pick-your-platform).
