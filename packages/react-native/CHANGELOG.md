# Changelog

## 0.45.2

- A queued chat message stays with its own chat and is no longer sent into whichever chat is open when the network returns.
- A late server reply no longer puts the customer back in a chat they left, and a slow search no longer replaces newer results.
- Needs `@ft-engage/sdk` 0.45.2.

## 0.45.1

- Messenger: a refused chat list stays on one screen that says why, with Try again. It no longer flickers to a dead "Sign in to chat" screen.
- Messenger: a chat list that fails to load no longer says there are no chats.
- Cached chats and unsent messages now belong to the user who wrote them and are cleared when the user changes.
- Needs `@ft-engage/sdk` 0.45.1.

## 0.45.0

- Messenger: the help articles your team published fill the Help tab, with search and a way to say whether an article helped. A help source you pass is still used instead.
- Messenger: customers pick one of the project's topics before a new chat, which places it in the right queue.
- Messenger: one chat can be muted on its own.
- Messenger: a signed in customer can have a chat emailed to them (Email me a copy).
- All four are off unless the project switches them on, and need a server with these endpoints.
- A rage burst is now the same on every SDK: three taps within a second and 48 logical pixels, reported once until the taps pause. Taps you report with `tap` and `touched` are marked in replay.
- This changes when `ui.rage_tap` is sent, so rage tap counts may differ from earlier releases.
- Needs `@ft-engage/sdk` 0.45.0.

## 0.44.0

- Messenger: customers see the tickets the team raised on their chats, with status, expected time, history and a way back to the chat.
- Customers can react to a message and see the team's reaction. `useChat` has `react`.
- Needs a server with these endpoints, and the project switches Tickets and Reactions, which are off by default.
- The call card in a chat says how the call went (missed, declined, cancelled or not answered).
- Messenger: pinned chats sit at the top of the list. Pins are kept on the device, for each signed in person.
- Messenger: search inside a chat, with the words marked, a match count and a button for earlier messages.
- A picture, voice note or file that is being sent shows how much has gone.
- Messenger: on tablets and other windows 720 wide or more, the list and the open chat sit side by side.
- Messenger: long press a message to reply, copy (when you pass `copy`) or delete for everyone; day and sender lines; a virtualised thread; a refused message says Not sent; the keyboard no longer covers the composer; and the Android back button steps out one level.
- The thread header has a More menu with search, pin and end chat, in place of the Talk to a person icon; Talk to a person sits under the conversation.
- Needs `@ft-engage/sdk` 0.44.0.

## 0.41.0

- `EngageMessenger`: chats, voice calls, updates, help and a walkthrough in one screen. `EngageScreenShare`: consent, red stop bar, pointer and highlight. Existing exports are unchanged. File, camera and voice buttons use pickers you pass in; calls need `react-native-webrtc` or your own `makeCall`. The messenger needs a server with the messenger endpoints; the older chat screens work with the server you have.
- The project's stricter masking setting, off by default, applies to error alerts and tap labels. While it is on, addresses are dropped and capitalised words that are not common interface words are covered. A new install sends no screen contents until it has read the setting.
- If you report taps yourself, pass `vw` and `vh` to `tap` so rage taps can be placed on a screen picture.
- `taskStarted`, `taskFinished` and `taskFailed` say where a task of yours begins and ends, so the console can show where people stop in it. Name the task, never the person or what they typed.
- Needs `@ft-engage/sdk` 0.41.0.
- Each part of an in-app message (heading, text, picture, button, divider, spacer, rating, countdown, code) can have its own width, height and space above, chosen in the console. No part's size changes another's. A part is never wider than the screen, and words in a fixed height scroll. Messages without these sizes are drawn as before. Needs the matching `@ft-engage/sdk` release.

## 0.40.0

- Names of people are masked on the device whether or not Edge AI is on, using a small model carried in the package: in screen titles, texts, button labels, field names, errors, dialogs, tap labels, error explanations and crash report messages. A single name that does not follow a greeting can still be missed. Needs the matching `@ft-engage/sdk` release.

## 0.39.0

- Inbox cards: with the matching `@ft-engage/sdk` release, `InboxMessage` carries `buttons`, `category`, `pinned` and `expiresAt` for your own inbox screen.
- Messages can be sized from the console: width and height as a share of the safe screen with limits in points, corner radius, padding, position and picture fit, with separate values for wide screens. Messages without a size draw as before. Slots follow it too.
- `EngageInApp` and `EngageSlot` keep to the console's attention limits and take a pop-up down on a marked screen. Needs the matching `@ft-engage/sdk` release.
- In-app messages set to show when the app opens now show at launch. Before, one that came due before the app drew its first screen was lost, and one that arrived just after opening waited for another start. Returning to the app also reads the messages again, at most every five minutes. Needs the matching `@ft-engage/sdk` release.
- A failed read of the messages is tried again at the next chance instead of after five minutes.

## 0.38.0

- In-app messages, banners and slots draw the font, weight, size, spacing and italic set in the console. List your own fonts in the new `fonts` prop of `EngageInApp` and `EngageSlot`. Needs the matching `@ft-engage/sdk` release.
- Replay masking uses the same rules as the iOS and Android SDKs, including the full list of field names.
- Replay masking: hidden values are replaced by placeholders in the shape of what was there, in place of dark boxes, and amounts of money are hidden unless the project switches them on. Needs a server that accepts `masks` and `zonetap` (deploy the server before shipping this).
- Dates with times and number ranges are no longer covered.
- Messages set to match your app are now drawn that way. Pass your React Navigation theme as `theme`, or colours and fonts as `design`; `insets` takes your safe areas. Messages saved without this setting look as they did.
- `<EngageSlot engage={engage} id="home_top" />` puts a banner or carousel from the console inside your screen. The slots you show are reported so the console can offer them.
- The app's brand colours, font names and shapes are reported for console previews. `shareDesign: false` turns the upload off.

## 0.37.0

- Chat, calls and inbox are tied to this device: the SDK makes a secret, keeps it with the install id and sends it with its requests, so a key and an install id are no longer enough to read them. Comes with `@ft-engage/sdk`; nothing to change in your app.

## 0.36.1

- `trackPush` reads permission and token again when the app returns to the front and after an in-app permission prompt, so a permission granted later no longer waits for a restart.
- A push token that cannot be read yet (iOS before the APNs token) no longer makes `trackPush` fail.
- Needs `@ft-engage/sdk` 0.36.1, which keeps the stored token.

## 0.36.0

- Replay shows the page as it was: only sensitive values are painted over. Use `frames: { level: 'inputs' }` for the old behaviour.
- Replay records clicks. Frames are sent on any network, up to 30 MB a day.
- A chat open in a hidden tab or a backgrounded app no longer stops reply notifications.
- With `@ft-engage/sdk` 0.36.0: in-app events are sent at once, a refused identity hash no longer holds back queued events, and `requireSealed` and `pinnedServerKeys` can be set (off by default).

## 0.35.0

- `useChat` returns `dismissConduct`, and `snapshot.conduct` holds the foul language warning to show. Calls from the team survive a dropped connection and joining a call the team is already ringing works, from `@ft-engage/sdk` 0.35.0.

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

- Version bump with the web SDK, which now sends Word, Excel, PowerPoint, CSV and text files in chat. `sendMedia('file', ...)` accepts them.

## 0.30.0

- Calls to the API are sealed (ECDH P-256, HKDF, AES-256-GCM) through one endpoint, with the path, query, key and body inside, when the server has a key. Turn it off with `encrypt: false`. Loads `react-native-get-random-values` for its random source.

## 0.29.0

- Version bump with the web and native SDKs; registration sends the app id (see the SDK changelog).

## 0.28.0

- Deferred deep links. `engage.handleLink(url)` and `useDeepLink((link) => ...)` (or `useDeepLink(engage, callback)`) deliver where a link leads, once, including the link that led to the install (`link.deferred`). `initEngage({ autoLinks: true })` reports every `https` link from `Linking.getInitialURL()` and the `url` event for you. Off until set.
- On an iPhone first open with no Apple Search Ads token, the SDK asks for a probable match by network and OS version, once. Matches are labelled `link.confidence === 'probable'`. Turn it off with `probableMatching: false`. Android sends only the Play install referrer.
- Exports `EngageDeepLink`.

## 0.27.0

- In-app messages version 2 in `<EngageInApp/>`: cards, banners, sheets, full screens, carousels, image areas with hotspots and a custom layout (`onCustom`), with the same blocks as the web. Banners no longer sit in a full-screen modal, so touches around them reach your app.
- `onAction` for `openScreen`, `openUrl`, `deepLink`, `openChat` and `pushPermission` (Android 13+ asks by itself); `onCopy` for copying codes, since React Native has no clipboard of its own. `inAppController(engage, open, options)` carries the same options.
- `initEngage({ screens: [...] })` and `engage.registerScreens` tell the console which screens the app can open.
- `app.opened` is reported at every session start and when the app returns to the front.
