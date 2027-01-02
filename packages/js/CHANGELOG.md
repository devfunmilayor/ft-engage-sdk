# Changelog

## 0.45.2

- A queued chat message stays with its own chat and is no longer sent into whichever chat is open when the network returns.
- A late server reply no longer puts the customer back in a chat they left, and a slow search no longer replaces newer results.

## 0.45.1

- Messenger: a refused chat list stays on one screen that says why, with Try again. It no longer flickers to a dead "Sign in to chat" screen.
- Messenger: a chat list that fails to load no longer says there are no chats.
- Cached chats and unsent messages now belong to the user who wrote them and are cleared when the user changes.
- A refused send gives the real reason instead of "Chat is paused".

## 0.45.0

- Messenger: the help articles your team published fill the Help tab, with search and a way to say whether an article helped. A help source you pass is still used instead.
- Messenger: customers pick one of the project's topics before a new chat, which places it in the right queue.
- Messenger: one chat can be muted on its own.
- Messenger: a signed in customer can have a chat emailed to them (Email me a copy).
- All four are off unless the project switches them on, and need a server with these endpoints.
- `FtEngageChat.send` takes a `topicId`.
- Screen replay marks the tap that completes a rage burst, as Flutter does. A rage burst is now the same on every SDK: three taps within a second and 48 logical pixels, reported once until the taps pause.
- This changes when `ui.rage_tap` is sent, so rage tap counts may differ from earlier releases.

## 0.44.0

- Messenger: customers see the tickets the team raised on their chats, with status, expected time, history and a way back to the chat.
- Customers can react to a message and see the team's reaction. The older chat widget shows them; `FtEngageChat.react` and `CHAT_REACTIONS` for your own screens.
- Needs a server with these endpoints, and the project switches Tickets and Reactions, which are off by default.
- The call card in a chat says how the call went (missed, declined, cancelled or not answered). The web chats now show the card, with a call back button.
- Messenger: pinned chats sit at the top of the list. Pins are kept on the device, for each signed in person.
- Messenger: search inside a chat, with the words marked, a match count and a button for earlier messages. The thread header now has a More menu with search, pin and end chat; Talk to a person sits under the conversation.
- A picture, voice note or file that is being sent shows how much has gone. Pass `put` to report it through your own uploader; with your own `fetch` and no `put`, none is shown.
- Messenger: on tablets and other windows 720 wide or more, the list and the open chat sit side by side. The web panel has a button to expand it, and a `wide` option to start that way.
- `searchMessages`, `markMatches`, `callCardTitle` and `callCardAlert` are exported.
- Error reports keep more of a long message: up to three parts (`message`, `message_2`, `message_3`) of 256 characters, masked and grouped as before.

## 0.41.0

- Web messenger: `startMessenger` from `@ft-engage/sdk/web` adds chats with history and search, voice calls (received, missed, dialled), updates, optional help articles and a walkthrough, and stays in step with the console. Switched off features are hidden. `startChatWidget` is unchanged. The messenger needs a server with the messenger endpoints; the older chat screens work with the server you have.
- `MessengerData`, `MessengerCall` and `visibleTabs` are exported for other platforms. Chat: `shareScreen`, `answerScreenShare(accept, tools)`, and `highlight` and `agentFrame` in the snapshot.
- Chat: an upload or message the server refuses for good (for example attachments switched off) is marked failed and no longer blocks what is queued behind it.
- A new project setting, off by default, masks names and addresses in screen text more strictly. While it is off, screen text, tap labels, field names and list rows are read and masked as before. While it is on, an address drops the whole piece of text and any capitalised word that is not a common interface word is covered (so product names, places and unusual words are covered too, and apps written in other languages will show little screen text). Until a new install has read the setting it sends no screen contents, so deploy a server with `GET /v1/sdk/settings` before shipping this.
- Taps and rage taps now carry the window size (`vw`, `vh`), so the console can place them on a screen picture. It is left out when unknown.
- `screenText`, `looksLikeAddress` and `readScreenSettings` are exported.
- `taskStarted`, `taskFinished` and `taskFailed` say where a task of yours begins and ends, so the console can show where people stop in it. Name the task, never the person or what they typed.
- Each part of an in-app message (heading, text, picture, button, divider, spacer, rating, countdown, code) can have its own width, height and space above, chosen in the console. No part's size changes another's. A part is never wider than the screen, and words in a fixed height scroll. Messages without these sizes are drawn as before.

## 0.40.0

- Names of people are masked on the device whether or not Edge AI is on, using a small model carried in the package: in screen titles, texts, button labels, field names, errors, dialogs, tap labels, error explanations and crash report messages. A single name that does not follow a greeting can still be missed.
- Web: the page reader no longer reads paragraphs, list rows or table cells as screen text. Only `h2`, `h3` and `dt` headings outside them are read.
- Web: links and buttons inside table cells, list rows outside navigation and similar records are no longer read as button labels, and taps on them carry no label.
- Web: typed values, picked options, editable text and anything inside `data-engage-sensitive` are never read as words. A browser validation message that may quote what was typed is reported as `Invalid`.
- Web: with no `screenName` option, parts of a path that hold an email address or a number of seven or more digits become `:id`.

## 0.39.0

- Inbox cards: `InboxMessage` carries `buttons`, `category`, `pinned` and `expiresAt` for your own inbox screen.
- Messages can be sized from the console: width and height as a share of the safe screen with limits in points, corner radius, padding, position and picture fit, with separate values for wide screens. Messages without a size draw as before. `resolveSize`; slots follow it too.
- Attention limits from the console are kept on the device: the daily pop-up limit, screens where nothing shows (also `engage.inApp.sensitiveScreens`), and promotions held after a failed payment. Drawing your own UI: listen to `inApp.onWithdraw`.
- In-app messages set to show when the app opens now show at launch. Before, one that came due before the app drew its first screen was lost, and one that arrived just after opening waited for another start. Returning to the page also reads the messages again, at most every five minutes.
- A failed read of the messages is tried again at the next chance instead of after five minutes.

## 0.38.0

- In-app messages, banners and slots draw the font, weight, size, spacing and italic set in the console. A named font must be one your page loads. `InboxMessage` carries `titleFont` and `bodyFont` for your inbox screen.
- Replay privacy: a touch on a PIN pad, a secure field or a sensitive area is kept as that area only (`zonetap`), once when entry starts and once when it ends. No key, position, label or keypad digit leaves the device. Touches elsewhere on the same screen are now recorded.
- New `data-engage-secure` for custom PIN pads and `data-engage-visible` to show amounts. Page snapshots no longer carry `title`, `alt`, `aria-*`, `data-*` values, link addresses or comments, and hidden inputs and frames leave no box.
- Replay masking: hidden values are replaced by placeholders in the shape of what was there, in place of dark boxes, and amounts of money are hidden unless the project switches them on. Needs a server that accepts `masks` and `zonetap` (deploy the server before shipping this).
- Dates with times and number ranges are no longer covered.
- Messages set to match your app are now drawn that way: the page's background, text, font and light or dark, your `--engage-*` CSS variables or `design`, alignment, columns, the window size, right-to-left, reduced motion and large text. Messages saved without this setting look as they did.
- Slots: `mountSlot(engage, element, 'home_top')`, or `<EngageSlot engage={engage} id="home_top" />` from `@ft-engage/sdk/react`, puts a banner or carousel from the console inside your page. The slots you show are reported so the console can offer them.
- `<EngageInApp />` for React on the web, from `@ft-engage/sdk/react`. React is an optional peer dependency.
- The page's brand colours, font names and shapes are reported for console previews. New `shareDesign: false` turns the upload off.
- New `resolveLook` (the same resolver as the other SDKs); `parseDesign` reads `adapt`, `style.dark` and each block's `align` and `row`.

## 0.37.0

- Chat, calls and inbox are tied to this device: the SDK makes a secret, keeps it with the install id and sends it with its requests, so a key and an install id are no longer enough to read them. `FtEngageChat.start` takes `deviceSecret`: needed when you pass `installId` with a different `storage`. `engage.chat` passes it for you.

## 0.36.1

- `setPush` without a token no longer discards the stored one, unless the status is `denied`.
- The token is sent only while the status is `granted`, as the register contract requires.

## 0.36.0

- Replay shows the page as it was: only sensitive values are painted over. Use `frames: { level: 'inputs' }` for the old behaviour.
- Replay records clicks. Frames are sent on any network, up to 30 MB a day.
- A chat open in a hidden tab or a backgrounded app no longer stops reply notifications.
- In-app events are sent at once.
- A refused identity hash no longer holds back the events queued behind it: the device carries on anonymously and `onIdentityRefused` says why.
- New `requireSealed` and `pinnedServerKeys` settings, both off by default.
- A successful reply that is not sealed is now refused and the call is tried again.

## 0.35.0

- A call from the team reaches the page again after a dropped connection: the live chat socket reconnects with a growing wait.
- `callSupport()` joins a call the team is already ringing, and `answerSupportCall` waits for the team's recording to be ready.
- The chat widget shows a warning when a message used foul language, and a strict warning that stays until it is closed. `snapshot.conduct` and `dismissConduct()` are on the chat engine.

## 0.33.0

- `engage.track(name, props, { revenue: { amount, currency } })` for events that earned money, in the smallest unit of the currency.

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

- Chat attachments: the chat widget now sends Word, Excel, PowerPoint, CSV and text files as well as pictures and PDFs, up to 10 MB, and says plainly when a file type is not accepted. `documentMime` and `ATTACH_ACCEPT` are available for your own screen.

## 0.30.0

- Live sockets are sealed too: a hello with a fresh key, then every frame sealed both ways, when the server has a key.
- Calls to the API are sealed (ECDH P-256, HKDF, AES-256-GCM) through one endpoint, with the path, query, key and body inside, when the server has a key. React Native loads `react-native-get-random-values` for its random source. Turn it off with `encrypt: false`. Adds the `@noble/curves`, `@noble/ciphers` and `@noble/hashes` dependencies.

## 0.29.0

- Registration sends `appId`: the one you set, else the site's hostname in the browser. The `x-engage-app` key restriction still uses only the one you set.

## 0.28.0

- Deferred deep links. `engage.handleLink(url)` reports an `https` universal or app link and resolves with `EngageDeepLink` (`route`, `params`, `url`, `source`, `campaign`, `link`, `deferred`, `method`, `confidence`). `engage.onDeepLink(callback)` delivers each link once and returns a function that stops it; a link that arrives before you listen waits for you, across restarts, for a day. Offline, a link is kept and tried again on the next start, for up to a day.
- `linkDomains: ['go.acme.com']` in the config makes `autoTrack` call `handleLink(location.href)` on load when the page is on one of those hosts. Without it, call `handleLink` yourself.
- `reportInstallSource` accepts `probable` and `osVersion` for an iPhone first open and delivers the link that led to the install with `deferred: true`. `probableMatching: false` turns the match off.

## 0.27.0

- In-app messages version 2: designs with cards, banners, sheets, full screens, carousels (dots, swipe, arrow keys), image areas with up to four tappable hotspots and a custom layout (`onCustom`). Blocks: heading, text, image, buttons (primary, secondary, text, up to three actions each), divider, spacer, rating, countdown and a copyable code. Style overrides, animations, light and dark mode and reduced motion are respected; Esc closes, Tab stays inside dialogs.
- `onAction(action)` on `mountInApp` and `autoTrack({ inAppOptions })` for `openScreen`, `openUrl`, `deepLink`, `openChat` and `pushPermission`; `close`, `page`, `track` and `copy` run in the SDK. Script and data links never open. The old `open(url)` option still works. Exports `EngageAction`, `runActions`, `parseAction`, `safeUrl` and `fillRoute`.
- `engage.registerScreens([{ route, name }])` tells the console which screens the app can open (`/v1/app/routes`), once per list, quietly offline.
- Messages are chosen by `priority` first, then the most recently updated. A message in the holdout is never shown; the SDK reports `inapp.held` once for it.
- A tap on a button or image area is reported once per message as `inapp.clicked` with the `button` label; a button that only closes or turns a page counts as a dismissal.
- `app.opened` is reported at every session start and when the page comes back to the front. Before, only `session.started` was sent, so messages triggered by "App opened" never showed on the web.
