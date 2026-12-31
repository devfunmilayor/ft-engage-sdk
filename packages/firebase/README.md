# ft_engage_firebase

Firebase Cloud Messaging push source for the FT.Engage Flutter SDK.

```dart
final engage = await FtEngage.init(
  publicKey: const String.fromEnvironment('ENGAGE_KEY'),
  endpoint: Uri.parse('https://engage-api-eeojamjqqa-ew.a.run.app'),
  pushSource: FirebasePushSource(),
);
await engage.requestPushPermission();
```

## Deliveries and opens

Without this, push campaigns show as sent but never as delivered or opened:

```dart
final tracker = PushTracker(track: engage.track);
await tracker.start();
```

To count arrivals on Android while the app is in the background or closed, call `keepBackgroundPush(message.data)` from your `FirebaseMessaging.onBackgroundMessage` handler; they are reported when the app is next started or resumed. On iOS such an arrival, never tapped, cannot be counted.

See [docs/push.md](../../docs/push.md) for what is sent, iOS notes and how to write your own source.

## Other platforms

FT.Engage also has SDKs for the web and React (`@ft-engage/sdk`), React Native (`@ft-engage/react-native`), native iOS (Swift) and native Android (Kotlin), and server libraries for Node.js, Python, Go and PHP, all on one protocol. See the [repository README](https://github.com/devfunmilayor/ft-engage-sdk#pick-your-platform).

Apache-2.0.
