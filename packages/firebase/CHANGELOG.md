# Changelog

## 0.45.0

- Works with `ft_engage_core` and `ft_engage_flutter` 0.45.0.

## 0.44.0

- Works with `ft_engage_core` and `ft_engage_flutter` 0.44.0.

## 0.43.0

- `keepBackgroundPush`, for your Firebase background handler: notifications that arrive on Android while the app is in the background or closed are reported as `push.received` when the app is next started or resumed.
- Works with `ft_engage_core` and `ft_engage_flutter` 0.43.0.

## 0.42.0

- Works with `ft_engage_core` and `ft_engage_flutter` 0.42.0.

## 0.41.0

- Works with `ft_engage_core` and `ft_engage_flutter` 0.41.0.
- `FirebasePushSource` reports notifications that arrive while the app is open and taps that bring it back from the background. Keep `PushTracker` for the tap that launches a closed app, and for links and buttons. Nothing is counted twice.

## 0.40.0

- Works with `ft_engage_core` and `ft_engage_flutter` 0.40.0.

## 0.39.0

- Works with ft_engage_flutter 0.39.0.

## 0.38.1

- A device that allowed notifications but had no token yet (iOS before the APNs token) is asked again until it has one.

## 0.38.0

- Works with ft_engage_flutter 0.38.0.

## 0.37.1

- Version bump to match ft_engage_core 0.37.1.

## 0.37.0

- Version bump to match ft_engage_core 0.37.0.

## 0.36.0

- Kept in step with `ft_engage_core` 0.36.0.

## 0.35.0

- Kept in step with `ft_engage_flutter` 0.35.0.

## 0.34.4

- Kept in step with `ft_engage_core` 0.34.4.

## 0.34.3

- Kept in step with `ft_engage_flutter` 0.34.3.

## 0.34.2

- Kept in step with `ft_engage_calls` 0.34.2.

## 0.34.1

- Kept in step with `ft_engage_flutter` 0.34.1.

## 0.34.0

- Kept in step with `ft_engage_core` 0.34.0.

## 0.33.0

- Version bump with the Dart and web SDKs: events can carry revenue.

## 0.32.5

- Version bump with the Dart SDK: chat composer layout and call lines in the chat history.

## 0.32.4

- Version bump with the Dart SDK: the chat can carry the customer's name and email.

## 0.32.3

- Version bump with the Dart SDK: Flutter web socket fix.

## 0.32.2

- Version bump with the Dart SDK: previous chats and a handoff fix.

## 0.32.1

- Version bump with the Dart SDK, which fixes the chat's live socket.

## 0.32.0

- Version bump with the Flutter SDK, which now lets customers call support from the app (recorded).

## 0.31.1

- Version bump with the Flutter SDK, which now starts session replay without route names and fixes the chat voice note timer.

## 0.31.0

- Moves to 0.31.0 with `ft_engage_flutter`. No other change.

## 0.30.0

- Moves to 0.30.0 with `ft_engage_flutter`. No other change.

## 0.29.0

- Version bump with the other packages; no change.

## 0.28.0

- Updated for ft_engage_flutter 0.28.0.

## 0.27.0

- `PushTracker(onChat:)`: called with the chat id when the person taps a support chat reply, so the app can open its chat screen (`EngageChatScreen.open(context, chat)`). `PushTracker.chatOf(data)` reads it from a notification you drew yourself.

## 0.25.0

- Updated for ft_engage_flutter 0.25.0.

## 0.24.0

- Updated for ft_engage_core 0.24.0 (one Sync request per flush).

## 0.23.0

- Released with `ft_engage_core` 0.23.0; no changes of its own.

## 0.22.0

- `PushTracker.buttonsOf(data)` and `tracker.opened(data, button: id)` for notifications your app draws, for example with flutter_local_notifications; a tapped button's link goes to `onLink` and the button is reported.
- Requires `ft_engage_flutter` 0.22.0.

## 0.21.0

- `PushTracker(onLink: ...)` hands the campaign's deep link to the app when a notification is tapped. `PushTracker.linkOf(data)` reads it.
- Requires `ft_engage_flutter` 0.21.0.

## 0.20.0

- Requires `ft_engage_flutter` 0.20.0.

## 0.19.0

- Requires `ft_engage_flutter` 0.19.0.

## 0.18.0

- Requires `ft_engage_flutter` 0.18.0.

## 0.17.0

- Requires `ft_engage_flutter` 0.17.0.

## 0.16.0

- Requires `ft_engage_flutter` 0.16.0.

## 0.15.0

- Requires `ft_engage_flutter` 0.15.0. No other changes.

## 0.14.0

- Version aligned with `ft_engage_flutter` 0.14.0.

## 0.13.0

- `PushTracker` reports `push.received` and `push.opened` for FT.Engage notifications, so campaigns show deliveries and opens for push.
- Requires `ft_engage_flutter` 0.13.0.

## 0.12.0

- Requires `ft_engage_flutter` 0.12.0. No other change.

## 0.11.0

- Requires `ft_engage_flutter` 0.11.0. No other change.

## 0.10.0

- Requires `ft_engage_flutter` 0.10.0. No other change.

## 0.9.0

- Follows `ft_engage_flutter` 0.9.0. No change of its own.

## 0.8.0

- First release. `FirebasePushSource` reads the notification permission and the FCM token through `firebase_messaging`, can ask for permission, and reports token refreshes so the device is registered again.
