# Changelog

## 0.45.0

- Works with `ft_engage_core` and `ft_engage_flutter` 0.45.0.

## 0.44.0

- Works with `ft_engage_core` and `ft_engage_flutter` 0.44.0.

## 0.43.0

- `engageCallAudio` gives the messenger voice calls: `EngageMessenger.open(context, chat, calls: engageCallAudio)`.
- Works with `ft_engage_core` and `ft_engage_flutter` 0.43.0.

## 0.42.0

- Works with `ft_engage_core` and `ft_engage_flutter` 0.42.0.

## 0.41.0

- Works with `ft_engage_core` and `ft_engage_flutter` 0.41.0.

## 0.40.0

- Works with `ft_engage_core` and `ft_engage_flutter` 0.40.0.

## 0.39.0

- Chat, calls and inbox are tied to this device: the SDK makes a secret, keeps it with the install id and sends it with its requests, so a key and an install id are no longer enough to read them. Upgrade this package together with the core: an older one cannot signal a call once the device has a secret.

## 0.38.0

- The call's live connection follows the client's sealing settings (`requireSealed`, `pinnedServerKeys`).
- Needs ft_engage_core 0.38.0.

## 0.37.1

- Version bump to match ft_engage_core 0.37.1.

## 0.37.0

- Version bump to match ft_engage_core 0.37.0.

## 0.36.0

- Kept in step with `ft_engage_core` 0.36.0.

## 0.35.0

- Calling while the team is calling you connects the two calls into one, and a busy call says so.

## 0.34.4

- Kept in step with `ft_engage_core` 0.34.4.

## 0.34.3

- Kept in step with `ft_engage_flutter` 0.34.3.

## 0.34.2

- A call with support shows when the team raises a hand, and the customer can raise one too. `SupportCall.raiseHand` and `SupportCall.teamHand` in Dart, with the same on Android, iOS and the web call class.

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

- `showSupportCall` and `SupportCallScreen`: the customer accepts that the call is recorded, calls, and gets mute, speaker and end with a "This call is recorded" badge. `SupportCall.place` says why a call could not start, and `SupportCall.connected` and `setSpeaker` are new.
- Every call with the team is recorded and the team plays a spoken notice when it connects; a call is refused rather than made unrecorded.

## 0.31.1

- Version bump with the Flutter SDK, which now starts session replay without route names and fixes the chat voice note timer.

## 0.31.0

- Moves to 0.31.0 with `ft_engage_core`. No other change.

## 0.30.0

- Moves to 0.30.0 with `ft_engage_core`. No other change.

## 0.29.0

- Version bump with the other packages; no change.

## 0.28.0

- Updated for ft_engage_core 0.28.0.

## 0.27.0

- Updated for ft_engage_core 0.27.0.

## 0.25.0

- Updated for ft_engage_core 0.25.0.

## 0.24.0

- The side that answers now sends the offer. Before, the caller's offer could be sent before anyone was listening, and the call never connected.

## 0.23.0

- First release: `SupportCall.call(client)` and `SupportCall.answer(client, callId)` for voice calls with the team over WebRTC, with mute and hang up.
