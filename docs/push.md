# Push notifications

| Platform | How push permission and the token reach FT.Engage |
|---|---|
| Flutter | A `PushSource`. `ft_engage_firebase` is a ready-made one for Firebase Cloud Messaging, described below. |
| Web and React | `engage.setPush(status, token)` with the token from Firebase Messaging for the web, and `handlePushClicks` in your service worker. |
| React Native | `trackPush(engage, messaging())` with `@react-native-firebase/messaging`. |
| iOS | `FtEngagePush.requestPermission(engage, token:)` or `FtEngagePush.sync(engage, token:)` with the Firebase Messaging token. |
| Android | `FtEngagePush.sync(engage, context, token)` from `FirebaseMessagingService.onNewToken` and at start. |
| Unity | `engage.SetPush(status, token)` with the token from your push plugin. Registration only: no display or receipts. Not yet run inside Unity. |

Every SDK keeps the push state on the device and sends it with every registration, so an app update or a new install id never resets a device to "unknown". In the web, iOS, Android and Unity SDKs, reporting a status without a token keeps the stored one unless the status is denied, and the token is sent only while the status is granted.

Sending is configured in the console under Channels: connect your own Firebase project there, and pushes go to the tokens your apps report.

The SDK tells FT.Engage whether a device can receive push and, when it can, which token to send to. It does this through a `PushSource`. The `ft_engage_firebase` package is a ready-made one for apps that use Firebase Cloud Messaging.

## Set up with Firebase

1. Add Firebase to your app the usual way (`firebase_core`, `flutterfire configure`, and on iOS an APNs key uploaded to Firebase).
2. Add the packages and initialise:

```dart
import 'package:firebase_core/firebase_core.dart';
import 'package:ft_engage_firebase/ft_engage_firebase.dart';
import 'package:ft_engage_flutter/ft_engage_flutter.dart';

await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
final engage = await FtEngage.init(
  publicKey: const String.fromEnvironment('ENGAGE_KEY'),
  endpoint: Uri.parse('https://engage-api-eeojamjqqa-ew.a.run.app'),
  pushSource: FirebasePushSource(),
);
```

3. Ask for permission at a moment that makes sense to the person, not at launch:

```dart
final state = await engage.requestPushPermission();
```

The SDK then registers the device with the new state and token. It never asks on its own.

## What is sent

| Situation | `pushStatus` | `pushToken` |
|---|---|---|
| Allowed (including iOS provisional) | `granted` | the FCM token, once Firebase has one |
| Refused, including "do not ask again" | `denied` | none |
| Not asked yet, or Firebase is not ready | `unknown` | none |

The token is read again when the app comes to the foreground, after `requestPushPermission`, and whenever Firebase rotates it. A rotation matters because a campaign sent to an old token fails, and a failed send is how an uninstall is guessed.

## On iOS

Firebase can take a moment to receive the APNs token after launch. Until it does, a granted device registers without a token; `FirebasePushSource` keeps asking, with a growing wait of up to a minute, and sends the token as soon as there is one. On web, pass `FirebasePushSource(vapidKey: '...')`.

## Your own source

Any class can be a source:

```dart
class MySource implements PushSource, PushChanges, PushPermission {
  Future<PushState> read() async => const PushState(status: 'granted', token: '...');
  Stream<void> get changes => myTokenRefreshes;
  Future<PushState> request() async => ...;
}
```

`PushChanges` and `PushPermission` are optional. With only `read`, the state is checked at start and on resume.

## Report deliveries and opens

With `FirebasePushSource`, `FtEngage.init` itself reports arrivals while the app is open and taps that bring it back from the background (from 0.41.0). Still start a `PushTracker`, which also reports the tap that launched a closed app, the most common open, and hands you links and buttons. On 0.40.0 and earlier nothing is reported without it:

```dart
final tracker = PushTracker(track: engage.track);
await tracker.start();
```

- A notification that arrives while the app is open is sent as `push.received`.
- A notification the person taps, including the one that launched the app, is sent as `push.opened`, once per notification.
- Both carry `send`, the id FT.Engage put in the notification's data. FT.Engage counts them only for the device the notification was sent to.
- Notifications from other senders and the silent checks used to estimate uninstalls are ignored.
- On Android, arrivals while the app is in the background or closed are reported once you call `keepBackgroundPush` from your background handler. The id is kept on the phone and sent as `push.received` when the app is next started or resumed, so the figure rises then, not when the notification arrived.

```dart
@pragma('vm:entry-point')
Future<void> onBackground(RemoteMessage message) => keepBackgroundPush(message.data);

FirebaseMessaging.onBackgroundMessage(onBackground);
```

- Firebase keeps one background handler. If your app registers more than one, call `keepBackgroundPush` from the one registered last.
- On iOS, a notification that arrives while the app is in the background or closed is not reported: iOS runs no app code for it. A later tap still counts it as delivered and opened.
- A notification your app draws itself, for example with flutter_local_notifications, is not known to Firebase when tapped. Report that tap with `tracker.opened(data)`.
- `getInitialMessage` hands out the launch notification only once. If your app also calls it, pass what you get to `tracker.opened(message.data)`, or whichever call runs second sees nothing.

## What this does not do

It does not display notifications, route taps to a screen in your app, or create Android notification channels. That is your app's job with Firebase. It also cannot be tested without a device and a Firebase project, so check a real send before you rely on it.

## Web

```ts
import { getMessaging, getToken, onMessage } from 'firebase/messaging';

const permission = await Notification.requestPermission();
const token = permission === 'granted' ? await getToken(getMessaging(), { vapidKey: '...' }) : undefined;
await engage.setPush(permission === 'granted' ? 'granted' : permission === 'denied' ? 'denied' : 'unknown', token);
onMessage(getMessaging(), (m) => engage.pushReceived(m.data ?? {}));
```

In your service worker, open the app when a notification is tapped. `autoTrack` reports the open from the `ft_push` parameter it adds:

```js
import { handlePushClicks } from '@ft-engage/sdk/sw';
handlePushClicks(self, { url: '/' });
```

## React Native

```ts
import messaging from '@react-native-firebase/messaging';
import { trackPush } from '@ft-engage/react-native';

await messaging().requestPermission();
const stop = await trackPush(engage, messaging());
```

It reports the permission and token (again when the app returns to the front, and on every new token), notifications that arrive while the app is open, and the notification that opened the app.

## iOS

Add Firebase Messaging, then:

```swift
let status = await FtEngagePush.requestPermission(engage, token: Messaging.messaging().fcmToken)

func messaging(_ messaging: Messaging, didReceiveRegistrationToken token: String?) {
    Task { await FtEngagePush.sync(engage, token: token) }
}

func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
    await engage.pushOpened(response.notification.request.content.userInfo)
}

func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
    await engage.pushReceived(notification.request.content.userInfo)
    return [.banner, .sound]
}
```

## Android

Add Firebase Messaging, then:

```kotlin
class Messages : FirebaseMessagingService() {
    override fun onNewToken(token: String) = FtEngagePush.sync(engage, this, token)
    override fun onMessageReceived(message: RemoteMessage) = engage.pushReceived(message.data)
}

// In the activity a notification opens:
FtEngagePush.openedFrom(engage, intent)
```

Ask for `POST_NOTIFICATIONS` on Android 13 and later at a moment that makes sense, then call `FtEngagePush.sync` again.

## Receipts

A notification that arrives while the app is open is sent as `push.received`, and one the person taps as `push.opened`, each with the `send` it belongs to (`stepId` in the notification data). FT.Engage counts them as delivered and read on the campaign. Silent uninstall checks and other senders' notifications are ignored, and an open is reported once.


## Images and deep links

A push campaign can carry an image (an https address) and a deep link, a URL or an in-app path such as `kudi://cards/new` or `/cards/new`. Android shows the image itself. On iOS, add a Notification Service Extension and use the image library:

```swift
// In the extension target, add the FtEngageNotifications library, then:
import FtEngageNotifications

class NotificationService: FtEngageNotificationService {}
```

When the person taps the notification, each SDK gives you the deep link to open:

| Platform | Read the link |
|---|---|
| Flutter | `PushTracker(track: ..., onLink: (link) => router.go(link))` |
| Web | `engage.pushOpened(data)` returns it; `handlePushClicks` opens web paths on your site |
| React Native | `trackPush(engage, messaging(), { onLink: (link) => Linking.openURL(link) })` |
| iOS | `let link = await engage.pushOpened(userInfo)` |
| Android | `val link = FtEngagePush.openedFrom(engage, intent)` |

The link is whatever the campaign sets; check it against the routes your app knows before you follow it.

## Buttons

A push campaign can have up to two buttons, each with a label and an optional link. A tapped button opens its own link, or the campaign's deep link when it has none, and `push.opened` carries the `button` id, so the console counts taps per button.

| Platform | How buttons show |
|---|---|
| Web | The browser shows them. `handlePushClicks` opens the button's page and `autoTrack` reports which one. |
| iOS, including Flutter and React Native apps | Add the `FtEngageNotifications` extension shown above. It registers the buttons as a notification category. In your `UNUserNotificationCenter` delegate, call `await FtEngagePush.opened(engage, response: response)`, which reports the button and returns its link. |
| Android | Set `EngageConfig(pushButtons = true)` and call `FtEngagePush.show(context, message.data, R.drawable.ic_notification)` from `onMessageReceived`. Pushes with buttons then come as data, and the SDK draws them with their image and buttons. `FtEngagePush.openedFrom(engage, intent)` reports the tapped button. |
| Flutter and React Native on Android | Buttons show when your app draws notifications itself, for example with flutter_local_notifications or Notifee. Pass `pushButtons: true` to `FtEngage.init` or the config, draw the buttons from `PushTracker.buttonsOf(data)` or `pushButtons(data)`, and report a tap with `tracker.opened(data, button: id)` or `engage.pushOpened(data, id)`. Without this, Android shows the notification without buttons. |

The `buttons` field in the notification data is a JSON array of `{ "id", "label", "link" }`. The rules for reading it are in `packages/contracts/fixtures/conformance/push_buttons.json`, and every SDK is tested against them.

