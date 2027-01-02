# Changelog

## 0.45.2

- A queued chat message stays with its own chat and is no longer sent into whichever chat is open when the network returns.
- A late server reply no longer puts the customer back in a chat they left, and a slow search no longer replaces newer results.

## 0.45.1

- Messenger: a refused chat list stays on one screen that says why, with Try again. It no longer flickers to a dead "Sign in to chat" screen.
- Messenger: a chat list that fails to load no longer says there are no chats.
- Cached chats and unsent messages now belong to the user who wrote them and are cleared when the user changes.

## 0.45.0

- Help articles, topics, muting one chat and a chat copy by email: `ChatTopicChoice`, `topics`, `mute`, `mutedChats` and `emailCopy` on `MessengerFeatures`; `setChatMuted` and `emailChat` on `EngageMessengerData`; `help`, `helpArticle` and `helpFeedback` on `MessengerApi`.
- `FtEngageChat.send` takes a `topicId`.
- All four are off unless the project switches them on, and need a server with these endpoints.

## 0.44.0

- `FtEngageChat.react`, `chatReactions` and `ChatMessage.reactions`; `loadTickets`, `ticket` and `TicketItem` on `EngageMessengerData`.
- Needs a server with these endpoints, and the project switches Tickets and Reactions, which are off by default.
- `togglePin` and `pins` on `EngageMessengerData`, `searchMessages` and `matchRanges`, and `ChatSnapshot.upload` with the `ProgressChatHttp` interface for transports that can report it. No count is given on the web.
- `ChatMeta.callReason` says why a call did not connect.
- Error reports keep more of a long message: up to three parts (`message`, `message_2`, `message_3`) of 256 characters, masked and grouped as before.

## 0.43.0

- Messenger data for `EngageMessenger`: features, badges, chat history, calls, updates and walkthrough progress, kept in step with the console, with voice call signalling and screen sharing tools.
- Chat: an upload or message the server refuses for good (for example attachments switched off) is marked failed and no longer blocks what is queued behind it.
- The client reads the project's stricter masking setting (`refreshScreenRules`, `screenRules`) and keeps it for the next start. `InsightsRecorder` follows it: off masks screen text as before, on also drops addresses and covers every capitalised word that is not a common interface word. A custom transport must implement `ReadTransport`, or screen contents are never sent. Until a new install has read the setting it sends no screen contents, so deploy a server with `GET /v1/sdk/settings` before shipping this.
- `taskStarted`, `taskFinished` and `taskFailed` say where a task of yours begins and ends, so the console can show where people stop in it. Name the task, never the person or what they typed.
- Each part of an in-app message (heading, text, picture, button, divider, spacer, rating, countdown, code) can have its own width, height and space above, chosen in the console. No part's size changes another's. A part is never wider than the screen, and words in a fixed height scroll. Messages without these sizes are drawn as before.

## 0.42.0

- Names of people are masked on the device whether or not Edge AI is on, using a small model carried in the package: in screen titles, texts, button labels, field names, errors, dialogs, tap labels, error explanations and crash report messages. A single name that does not follow a greeting can still be missed.
- This makes the package slightly larger.

## 0.41.0

- Inbox cards: `InboxMessage` carries `buttons`, `category`, `pinned` and `expiresAt` for campaigns that send a card.
- Messages can be sized from the console: width and height as a share of the safe screen with limits in points, corner radius, padding, position and picture fit, with separate values for wide screens. Messages without a size draw as before. `InAppSize` and `resolveInAppSize`.
- `InAppEngine` keeps to the console's attention limits, also offline: a daily pop-up limit, `sensitiveScreens` and `screenChanged` for screens where nothing shows, `withdrawn` for a message that must come down, and promotions held after a failed payment.
- In-app messages set to show when the app opens now show at launch. Before, one that came due before the app drew its first screen was lost, and one that arrived just after opening waited for another start. On Flutter the lost message also held the screen, so no other in-app message showed until the app was started again. New `InAppEngine.release`.
- A failed read of the messages is tried again at the next chance instead of after five minutes.
- `EngageClient.pushReceived` and `pushOpened` report a notification from its payload data.
- `push.received` and `push.opened` for the same send (and button) are queued once, however many callers report them.

## 0.40.0

- A held-back (holdout) message no longer blocks the pop-ups behind it: it is reported `inapp.held` and the next matching message is offered, as on the other platforms.
- Messages can set the font, weight, size, spacing and italic of each block (`InAppFont`). `InboxMessage` carries `titleFont` and `bodyFont`.
- Replay privacy: a touch on a PIN pad, a secure field or a sensitive area is kept as that area only (`zonetap`), once when entry starts and once when it ends. No key, position, label or keypad digit leaves the device. Touches elsewhere on the same screen are now recorded.
- `PrivacyLevel.sensitive` rules add `amountSpans`, `amountLabel`, `maskShape` and `EngageClient.showAmounts`. `maskingVersion` is 3.
- Replay masking: hidden values are replaced by placeholders in the shape of what was there, in place of dark boxes, and amounts of money are hidden unless the project switches them on. Needs a server that accepts `masks` and `zonetap` (deploy the server before shipping this).
- Dates with times and number ranges are no longer covered.
- Adaptive in-app designs: `resolveLook` works out colours, shape, size and rows from a design with `adapt: 1`, the app's theme and the window. `InAppDesign` now reads `adapt`, `style.dark` and each block's `align` and `row`.
- `EngageClient.reportAppLook` sends the app's brand colours, type and shape to `POST /v1/app-look`: only when they change, at most once a day, within the consent gate, and not with `EngageConfig.shareDesign: false`.
- Slots: `InAppMessage.slot`, and `InAppEngine.slotMessage`, `slotShown`, `slotTapped`, `slotClosed` and `onChange` for drawing them. A slot message is never offered on `due`.
- `EngageClient.slotSeen` reports the slots an install has shown to `POST /v1/slots`.
- `EngageConfig.renderer` tells the server, with the in-app feed, what can be drawn.

## 0.39.0

- Chat, calls and inbox are tied to this device: the SDK makes a secret, keeps it with the install id and sends it with its requests, so a key and an install id are no longer enough to read them. `FtEngageChat.start` takes `deviceSecret`: pass `client.deviceSecret` if you pass `installId` with a different `store`. `liveIdentity` now carries `deviceSecret`.

## 0.38.0

- Replay shows the real screen: only sensitive values are painted over (passwords, PINs, codes, BVN, NIN, SSN, SIN, card, account and ID numbers, emails and phone numbers). Names and amounts are now visible; use `PrivacyLevel.inputs` for the old behaviour.
- Replay shows taps and swipes. Frames are taken more often and on any network, up to 30 MB a day.
- Support chat: a chat screen left open in the background no longer stops reply notifications, and `EngageChatScreen.openFromPush` opens the right chat from a tapped notification, even one that launched the app.
- In-app events are sent at once.
- A refused identity hash no longer holds back the events queued behind it: the device carries on anonymously and `onIdentityRefused` says why.
- New `EngageConfig.seal` (`SealPolicy`), also on `FtEngageChat.start`, to require sealed calls or pin the server key. Off by default.
- A successful reply that is not sealed is now refused and the call is tried again.

## 0.37.1

- Version bump to match ft_engage_flutter 0.37.1.

## 0.37.0

- Replay pictures are no longer lost. They go on mobile data as well as Wi-Fi, wait for the next day when over the daily budget (now 12 MB), are tried again when the install is not yet known, retry on their own every 30 seconds, and a failed error picture is kept. Pictures are sharper: 480 px wide, up to 40 a visit. Needs a platform version that accepts pictures up to 650 KB.

## 0.36.0

- `RegisterInfo` takes `installedAt` and `appUpdatedAt`. Needs a platform version that accepts them.

## 0.35.0

- `placeSupportCall` joins a call the team is already ringing (`SupportCallAttempt.merged`) and reports `CallRefusal.busy` when a call is under way.
- `ChatSnapshot.conduct` carries the warning for foul language, and `dismissConduct` clears it.

## 0.34.4

- A call from the team now reaches the app. The live chat subscription did not ask for the ringing call, so Flutter apps never saw it, and it did not reconnect after the socket dropped. It now asks for the call and reconnects with a growing wait.

## 0.34.3

- Kept in step with `ft_engage_flutter` 0.34.3.

## 0.34.2

- Kept in step with `ft_engage_calls` 0.34.2.

## 0.34.1

- Kept in step with `ft_engage_flutter` 0.34.1.

## 0.34.0

- `RegisterInfo.deviceModel`: the phone's model is sent at registration so the console can show which device a person uses. Optional.

## 0.33.0

- `Revenue` and `track(..., revenue: Revenue(250000, 'NGN'))`: an event can say how much money it earned, in the smallest unit of the currency. Kept apart from props so FT.Engage can total it for lifetime value. Optional, and only sent when the app passes it.

## 0.32.5

- A call now shows in the chat history, worded for the customer (`You called`, `Missed call from support`, with how long it lasted). Older apps keep showing the server's wording.

## 0.32.4

- `FtEngageChat.start(name: ..., email: ...)` and `engage.chat(chatKey, name: ..., email: ...)`: the customer's name and email are sent with their messages, so the team sees who they are in the inbox instead of Visitor. Optional, display only.

## 0.32.3

- Flutter web: sealed socket frames no longer throw `Uint64 accessor not supported by dart2js`. The nonce is now built from two 32-bit writes (same bytes), and a test bans 64-bit ByteData accessors.

## 0.32.2

- A reply to a chat action (such as asking for a person) can no longer move the chat back to an older state than the live updates already showed, so a chat taken by a person does not flip back to Waiting.
- `FtEngageChat.transcript(conversationId)` reads the messages of an earlier chat.

## 0.32.1

- Fixes the chat's live socket: `connection_init` was sent in plain text before the sealed handshake finished, so the server dropped the socket, messages did not arrive live and the chat reported a 10 second timeout. A frame written before the channel is ready now waits and goes out sealed, in order.

## 0.32.0

- `placeSupportCall()` returns the call or the reason there is none (`CallRefusal`: needs an agent, minutes used up, not recordable, no chat, unavailable). `answerSupportCall` waits a few seconds while the team sets up the recording. Every call with the team is recorded.

## 0.31.1

- Replay and insights no longer wait for the app to name a screen. Until a real name arrives the first tap, scroll or screen content lands on a default `app` screen, so a session replay always starts. `InsightsRecorder.fallbackScreen` is that name.

## 0.31.0

- `chatDocumentMime`, `chatDocumentKind`, `chatDocumentExtensions` and `chatDocumentMaxBytes`: which documents the chat accepts (PDF, Word, Excel, PowerPoint, CSV, text, up to 10 MB).

## 0.30.0

- Calls to the API are sealed (ECDH P-256, HKDF, AES-256-GCM) through one endpoint, with the path, query, key and body inside, when the server has a key. Turn it off with `encrypt: false`. Live sockets are sealed too.

## 0.29.0

- Registration sends `appId`: the one you set in the config, else the one the platform SDK reads (`RegisterInfo.appId`), so every install says which app it belongs to.

## 0.28.0

- Deferred deep links. `EngageDeepLink` (`route`, `params`, `url`, `source`, `campaign`, `link`, `deferred`, `method`, `confidence`) says where a link leads. `client.handleLink(Uri)` reports an `https` universal or app link to `/v1/attribution/open` and delivers the answer; other schemes are ignored. Offline, or on a busy server, the link is kept and `retryLinks()` sends it on the next start, for up to 24 hours.
- `client.links.stream` delivers each link once. A link that arrives before anything listens waits (one is kept, across restarts, for a day), and a link delivered in the last five minutes is not delivered again, so a launch link replayed by the system does not navigate twice.
- The link that led to the install is delivered once per install with `deferred: true`, after `reportAttribution`. `AttributionResult` gains `deepLinkValue` and `confidence` (`exact` or `probable`).
- `reportAttribution(probable: true, osVersion: '17.2')` asks for a match by network and OS version when there is no referrer or Apple token. `EngageConfig.probableMatching` (default true) lets apps turn it off.

## 0.27.0

- In-app messages, version 2: `InAppMessage.design` (`InAppDesign`) carries layouts (card, banner, sheet, full screen, carousel, tappable image, custom), pages of blocks (heading, text, image with hotspots, buttons, divider, spacer, rating, countdown, code) and style, with `priority` (higher first, ties to the newest) and `holdout`. A message in the holdout is never shown; `inapp.held` is reported once.
- `EngageAction` (`openScreen`, `openUrl`, `deepLink`, `close`, `pushPermission`, `openChat`, `track`, `copy`, `page`) and `EngageActionHandler`. `javascript:`, `data:` and `file:` addresses are never passed on. A plain message's link becomes an action through `plainAction`.
- `registerScreens(List<EngageScreen>)` and `retryScreens()` tell FT.Engage which screens your app can open, so the console can offer them as destinations. An unchanged list is not sent again for a week; offline, it is kept.


- Chat: `snapshot.theme.light`/`dark` (`ChatPalette`) carry the server's colours for each mode; null from older servers.
- Rep identity: `conversation.agentAvatarUrl`, `message.authorAvatarUrl` and `meta.avatarUrl` on "joined" lines.
- While the AI agent writes, `agentTyping` is "AI assistant"; it clears when the answer arrives or a person takes over.
- `setNotifications(bool)` and `snapshot.notify`: the customer's chat notification switch, kept on the device and sent with each session.

## 0.25.0

- Chat v2: `FtEngageChat.start(chatKey:)`, with its own chat key and an hour-long session. Offline-first (history cached, messages queued and sent once), live while the screen is shown (`show`/`hide`), photos and voice notes uploaded straight to storage, replies, read ticks, typing, end, rating, and capture reports. `snapshot` and `changes` give everything a screen draws.
- Screen sharing: `snapshot.screen`, `screenAskedBy` and `point`; `answerScreenShare`, `stopScreenShare` and `sendScreenFrame`. The live socket stays open while sharing.
- A reply to a message that is still sending points at its stored copy, and a message the server refuses for good leaves the queue with the reason in `snapshot.error`.

## 0.24.0

- Each flush is now one GraphQL `Sync` request (persisted operation `Sync.v1`) instead of up to five REST calls. Servers without Sync get the REST calls automatically; `EngageConfig(sync: false)` keeps them.
- Fixed: a registration or identity change made while the previous one was in flight could be cleared.

## 0.23.0

- Support chat: `supportChat()`, `sendSupportMessage(body)` (the AI agent's answer comes back with it), `talkToPerson()` and `watchSupportChat()`, which pushes replies over the live socket while listened to. Set `EngageConfig(liveEndpoint:)`.
- Voice calls (with the new `ft_engage_calls` package): `startSupportCall()`, `answerSupportCall(id)` and `endSupportCall(id)`; the live chat carries a ringing or active `call`.

## 0.22.0

- `PushButton.listOf(data)` reads a notification's buttons and `PushButton.targetOf(data, button)` where a tap goes, by the shared conformance rules.
- `RegisterInfo(pushButtons: true)` tells the platform the app draws notifications itself.

## 0.21.0

- App Inbox: `EngageClient.inbox()`, `markInboxRead(ids)` and `removeFromInbox(ids)`, with `Inbox` and `InboxMessage`.

## 0.20.0

- `EngageClient.recordConsent` records each choice a person makes as a consent receipt under the Nigeria Data Protection Act, with a link they can open; offline, the choices are kept and sent with the next flush.

## 0.19.0

- App integrity: `EngageClient.checkIntegrity` reports device checks with a one-time server challenge and an optional attestation, `riskOf` and `bandOf` score them the same way as every platform, and `app.integrity` is tracked when the risk band changes.

## 0.18.0

- Engage Edge AI: `TextModel`, `StruggleModel`, `StruggleTracker`, `maskNames`, `loadModels` and the help agent (`explainError`, `OnDeviceModel`). Events gain `ai_kind`, `ai_code` and `ai_v`, and `ui.struggle` is sent when a visit looks stuck. Only labels and scores leave the device.
- `InAppEngine.offerHelp` shows on-device help, at most once a day per error meaning.

## 0.17.0

- Real-screen frames: `FrameConfig`, `PrivacyLevel`, `FrameReason`, `FrameUploader` (error frames at once, the rest on Wi-Fi only, a daily budget, replay off stops everything), `averageHash` and replay `frame` events with the masked error message. Taps are no longer part of replay.
- `ReplayConfig(frames: ...)` turns frames on with replay.

## 0.16.0

- `reportIssue(kind, ...)` reports a problem the person just hit (a failed sign in, payment, verification or code) with the email or phone they typed and the request id. It is masked, has no place for a password, is kept across restarts if offline and is sent before events. `IssueKind` and `buildIssue` are exported.
- In-app messages marked `direct` (replies to a reported issue) are offered as soon as they arrive.
- A dialog or an error now counts as screen content, so an error shown alone in a dialog is reported.
- The in-app engine and `redactText` pass the shared conformance cases every SDK now runs.

## 0.15.0

- In-app messages carry where they sit (`position`: top, center or bottom), an optional https image (`imageUrl`) and the order of their parts (`parts`: image, title, body, button), as set in the console's drag-and-drop editor. Unknown values fall back to the old layout.

## 0.14.0

- `ScreenDigest`, `ScreenField` and `ScreenError` describe what is on a screen in words, masked, and turn it into compact event properties.
- `InsightsRecorder.content` sends `screen.changed` when the screen meaningfully changes and `ui.error_shown` for each new visible error. `InsightsRecorder.error` sends `app.error` with an `ErrorReport` and the `Trail` of recent steps.
- `redactText` masks emails, amounts of money and runs of four or more digits.
- `InsightsConfig` takes `screenContent`, `contentInterval` and `errors`. `ReplayConfig` takes `captureScreenText`.

## 0.13.0

- `InAppEngine` and `InAppMessage`: fetch, keep and choose in-app messages on the device, with per-person limits. `EngageClient.fetchInApp` and `onTracked`. `ReadTransport`, which `HttpTransport` now implements.
- `SessionTracker` splits app use into sessions and reports `session.started` and `session.ended` with the session number and length. `forget()` clears it.
- Event property names that look like secrets (pin, password, passcode, secret, token, otp, cvv, cvc, card, ssn, bvn, nin, iban, account, routing, security, credential, mnemonic, seed, passport) are refused, and so is a value that is a card number. Previously only money-like names were refused.
- `FieldPolicy` and `FieldFacts`: the rules for deciding whether a text box may be read.
- `ReplayConfig.captureFieldText` (off by default) and `InsightsConfig.forms` (on by default).
- `resolveTimezone` and `timezoneFromOffset` turn what a device knows about its time zone into an IANA name the server can use.

## 0.12.0

- `identify` takes `userHashExpiresAt`, the deadline your server signed into the identity hash. It is sent as `userHashExpiresAt` (whole seconds since 1970) together with `userHash`, and the pair is kept together when an identify is merged with an earlier one that has not been sent yet. Giving a deadline without a hash, or a date before 1970 or after 2100, throws `InvalidIdentityException`. Nothing changes for apps that do not use it.

## 0.11.0

- `reportAttribution({referrer, appleToken})` reports the install referrer or an Apple Search Ads token to the attribution route and returns an `AttributionResult`, remembered on the device once attributed. `trackLinkOpened(Uri)` tracks a `link.opened` event with only the host and utm tags.

## 0.10.0

- `logout()` now also tells the server to unlink this install from the person (`POST /v1/logout` with the install id), so a shared device stops receiving the previous person's messages. A request that could not be sent is kept, retried, and always goes before the next identify.

## 0.9.0

- `EngageConfig.appId` is sent as the `x-engage-app` header on every request, so a project can limit a key to named apps. It is a label, not proof of identity: anyone can copy it, so pair it with an origin list for browsers and a daily quota.

## 0.7.0

- `ReplayBuffer` and `ReplayConfig`: record a session as wireframe snapshots plus taps, scrolls and app state marks, cut into chunks and sent with `EngageClient.postReplay`. Chunks that cannot be delivered are kept (the newest 20) and retried, and a server that has replay turned off stops the recording.
- `InsightsRecorder` takes an optional `InsightsListener` to follow sessions, screens, taps and scrolling.

## 0.6.0

- Screen names are cleaned by default: ids, UUIDs and long tokens in a route become `:id` and query strings are dropped, so `/order/8841?tab=2` is the screen `/order/:id`. Turn it off with `normalizeScreens: false` or supply your own `screenName`.
- Taps on a scrolling screen carry `so` (scroll offset) and `ch` (page height), so heatmaps can show the whole page.
- The deepest scroll depth is written to storage as it grows and sent on the next start if the app was killed, at its original time and marked `recovered`.
- `EngageClient.track` accepts an optional `at` time.

## 0.5.0

- `InsightsRecorder` and `InsightsConfig`: turn screen views, taps, rage taps, scroll depth and a session id into events (`screen.viewed`, `ui.tap`, `ui.rage_tap`, `ui.scroll_depth`). Positions are fractions of the screen, never text. Pure Dart so it can be tested without a device.

## 0.4.0

- `identify` accepts `userHash`, the HMAC your server makes for the user id, for projects that require signed identity. It is validated, kept when calls merge, and dropped when a different user identifies.

## 0.3.0

- `identify` now takes optional `email`, `phone`, `traits` and `marketingConsent`, validates them, and delivers them to `/v1/identify` after registration. Waiting identity is stored, merged, retried and cleared like the registration.
- New `logout()`, and new `InvalidIdentityException`.
- Existing `identify(userId)` calls keep working, but a user id must now be 1 to 128 characters of letters, digits and `_ . : @ + -`, and the call also links the install to the person on the server.

## 0.2.0

- Storage is now `EngageStorage`: a key-value store plus an ordered event queue (`EventStorage`). Adding an event no longer rewrites the whole queue.
- Queue operations run in order, and a flush always reads the queue from storage.
- An unreadable stored event is discarded instead of blocking delivery.
- The `store:` parameter of `EngageClient.create` is now `storage:`.

## 0.1.0

- Identity, offline queue with persistence behind `KeyValueStore`, batching (at most 50), retry with capped exponential backoff, consent state, `Transport` and `Clock` interfaces.
- Client-side rejection of financial-looking property keys.
- `forget()` clears local identity and the queue.
