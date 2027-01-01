# API reference

Every public call, per platform. The rules for identity, delivery and errors at the end apply to all of them.

| Platform | Section |
|---|---|
| Flutter | [Flutter](#flutter) |
| Web and React | [Web and React](#web-and-react) |
| React Native | [React Native](#react-native) |
| iOS | [iOS](#ios) |
| Android | [Android](#android) |
| Node.js, Python, Go, PHP | [Server libraries](#server-libraries) |

## Flutter

### FtEngage (ft_engage_flutter)

| Member | Purpose |
|---|---|
| `FtEngage.init({publicKey, endpoint, requireConsent, appVersion, appId, timezone, sessionTimeout, inAppMessages, pushSource, transport, storage, flushInterval, observeLifecycle, insights, replay})` | Create the client. `publicKey` and `endpoint` are required, and there is no default endpoint. `timezone` is the device's IANA time zone, such as `Africa/Lagos`, for example from the `flutter_timezone` package. Without it the SDK sends `UTC` or an `Etc/GMT` zone worked out from the device's offset, and nothing for offsets that are not whole hours. Campaigns that deliver at a local hour use it. |
| `identify(userId, {userHash, email, phone, traits, marketingConsent})` | Link this install to a person and tag later events with the user id. Sends `/v1/identify` after registration. Throws `InvalidIdentityException` for a bad value. See below. |
| `logout()` | Stop tagging events with the user id, drop any identity still waiting to be sent, and ask the server to unlink this install from the person (`POST /v1/logout`). If the device is offline the request is kept and retried before the next identify. Keeps the install id and consent. |
| `reportIssue(kind, {code, message, screen, httpStatus, requestId, attemptedEmail, attemptedPhone, props})` | Report a problem the person just hit, such as `IssueKind.signInFailed`. Sends at once, keeps it if offline, then fetches any reply to show in the app. Returns true once delivered. See [issues.md](issues.md). |
| `track(name, {props, screen})` | Queue an event. Throws `InvalidEventException` for a bad name or property. |
| `setConsent(state)` | `granted`, `denied` or `unknown`. |
| `flush()` | Send queued events now. Returns a `FlushResult`. |
| `screen(name)` | Record that a screen appeared, for apps without named routes. Does nothing unless insights are on. |
| `navigatorObserver` | Add to `navigatorObservers` so named routes become screens. |
| `forget()` | Clear identity, queue, consent and registration, and issue a new install id. |
| `inApp` | The `InAppEngine` that decides when to show in-app messages, or `null` with `inAppMessages: false`. Draw them with `EngageInApp`. See [in-app.md](in-app.md). |
| `dispose()` | Stop lifecycle observation and timers. |
| `client` | The underlying `EngageClient`. |

Automatic events: `app.opened` on init, `app.foregrounded` on resume, `app.backgrounded` on pause.

Sessions: a session starts at launch, or on resume after more than `sessionTimeout` (30 minutes by default) without the app in use, and is sent as `session.started` with `session_number` and `first`. When the next session starts, the previous one is sent as `session.ended` with `session_number` and `duration_seconds`, timed at its last activity. Pass `sessionTimeout: null` to turn sessions off. `engage.sessions` is the `SessionTracker`, or `null` when off.

### EngageClient (ft_engage_core)

Same methods, plus `register(RegisterInfo)`, `installId`, `userId`, `consent`, `pendingCount` and `flush({force})`. Inject `Transport`, `EngageStorage`, `Clock` and `IdGenerator` for tests. `EngageStorage` combines a small key-value store with an ordered event queue, and `MemoryStore` is the in-memory version.

## Web and React

`@ft-engage/sdk`, for any browser app.

| Member | Purpose |
|---|---|
| `FtEngage.init({publicKey, endpoint, platform, appVersion, appId, storage, requireConsent, timezone, locale, sessionTimeoutMs, batchSize, flushIntervalMs, maxQueue})` | Start the client. Use `platform: 'web'` and `storage: browserStorage()` in a browser. |
| `identify(userId, {email, phone, traits, consent, userHash, userHashExpiresAt})` | Link this install to a person. `consent` records marketing choices per channel. |
| `logout()` | Unlink the install on the server and stop tagging events. |
| `reportIssue(kind, {code, message, screen, httpStatus, requestId, attemptedEmail, attemptedPhone, props})` | Report a problem the person just hit, such as `'sign_in_failed'`. Resolves true once delivered; kept and retried otherwise. See [issues.md](issues.md). |
| `track(name, props, {screen})` | Queue an event. Bad names and money-like properties are dropped. |
| `screen(name)` | Record a screen yourself. |
| `content({title, texts, buttons, fields, errors, images, listItems, dialog})` | Describe what is on screen. Text is masked first. |
| `tap({x, y, label, dead})` | Record a tap, as fractions of the screen. |
| `error(error, {fatal, source})` | Report an error with the trail of what the person did. |
| `openedFrom(link)` | Record UTM tags and ad click ids from the link that opened the app. |
| `setConsent(granted)` | With `requireConsent`, start or stop collecting. |
| `setPush(status, token)` | Report push permission and token. Kept and sent with every registration. |
| `inApp`, `mountInApp(engage, {style})` | The in-app engine, and the renderer from `@ft-engage/sdk/web`. See [in-app.md](in-app.md). |
| `pushReceived(data)`, `pushOpened(data)` | Report our notifications arriving and being tapped. `handlePushClicks(self)` from `@ft-engage/sdk/sw` does the tap for you. |
| `forget()` | Clear the device and start again with a new install id. |
| `flush(force)`, `close()` | Send now, and stop timers. |

`autoTrack(engage, {screens, taps, errors, content, contentIntervalMs, screenName})` from `@ft-engage/sdk/web` does screens, clicks, errors, page content and the opening link for you, and returns a function that stops it. See [packages/js](../packages/js/README.md).

## React Native

`@ft-engage/react-native` wraps the web client with what a phone needs.

| Member | Purpose |
|---|---|
| `initEngage(config)` | Start the client with AsyncStorage, crash reporting and deep links. `config` takes everything `FtEngage.init` does except `platform` and `storage`, plus `errors: false` and `links: false`. Returns `{ engage, stop }`. |
| `trackNavigation(engage, state)` | Call from React Navigation's `onReady` and `onStateChange` to record screens. |
| `trackPush(engage, messaging())` | Report push permission, token and receipts from React Native Firebase. |
| `<EngageInApp engage={engage} />` | Draw in-app messages. Error alerts (`Alert.alert`) are reported as errors people saw. |
| `engage.*` | Every web client call above. |

## iOS

The `FtEngage` Swift package, iOS 14 and later.

| Member | Purpose |
|---|---|
| `FtEngage(config: EngageConfig(publicKey, endpoint, appVersion, appId))` | Start the client. `EngageConfig` also has `batchSize`, `maxQueue` and `sessionTimeout`. |
| `FtEngageUIKit.start(engage)` | Record view controllers as screens, read screens every 1.5 seconds, record taps and crashes, and flush in the background. |
| `FtEngageUIKit.opened(url)` | Record UTM tags and ad click ids from the link that opened the app. |
| `identify(_ userId, email:, phone:, traits:, userHash:, userHashExpiresAt:, marketingConsent:)` | Link this install to a person, with a signed hash when your project requires one and marketing consent per channel. |
| `EngageConfig(..., requireConsent: true)`, `setConsent(_ granted)`, `canCollect` | Collect nothing until the person agrees. Denying clears everything waiting. |
| `forget()` | Clear the device and start again with a new install id. |
| `setPush(_ status, token:)`, `pushReceived(_)`, `pushOpened(_)`, `FtEngagePush.requestPermission`, `FtEngagePush.sync` | Push permission, token and receipts. See [push.md](push.md). |
| `FtEngageInApp.attach(engage, style:)`, `.engageInApp(engage)` | Draw in-app messages in UIKit or SwiftUI. `inApp` is the engine. |
| `logout()` | Unlink the install on the server. |
| `reportIssue(_ kind, code:, message:, screen:, httpStatus:, requestId:, attemptedEmail:, attemptedPhone:, props:)` | Report a problem the person just hit, such as `.signInFailed`. Throws `IssueError` for a secret-looking property. See [issues.md](issues.md). |
| `track(_ name, _ props, revenue:)` | Queue an event, with `try Revenue(250000, "NGN")` when it earned money. |
| `screen(_ name)`, `content(_)`, `tap(x:y:label:dead:)` | Report screens, what is on them and taps yourself, for SwiftUI. |
| `error(_ error, fatal:)` | Report an error. |
| `flush(force:)` | Send now. |
| `view.engageSensitive = true` | Keep a view out of screen reading. |

## Android

The Kotlin library, minSdk 23.

| Member | Purpose |
|---|---|
| `FtEngageAndroid.start(application, EngageConfig(publicKey, endpoint, appVersion, appId))` | Start the client and record activities, screen content every 1.5 seconds, taps, crashes and opening links. `EngageConfig` also has `batchSize`, `maxQueue` and `sessionTimeoutMs`. |
| `identify(userId, email, traits, phone, userHash, userHashExpiresAt, marketingConsent)` | Link this install to a person, with a signed hash when your project requires one and marketing consent per channel. |
| `EngageConfig(..., requireConsent = true)`, `setConsent(granted)`, `canCollect` | Collect nothing until the person agrees. Denying clears everything waiting. |
| `forget()` | Clear the device and start again with a new install id. |
| `setPush(status, token)`, `pushReceived(data)`, `pushOpened(data)`, `FtEngagePush.sync`, `FtEngagePush.openedFrom` | Push permission, token and receipts. See [push.md](push.md). |
| `FtEngageInApp.attach(engage, application, style)` | Draw in-app messages over the current activity. `inApp` is the engine. |
| `logout()` | Unlink the install on the server. |
| `reportIssue(kind, code, message, screen, httpStatus, requestId, attemptedEmail, attemptedPhone, props)` | Report a problem the person just hit, such as `IssueKind.SIGN_IN_FAILED`. Sends in the background and keeps it if offline. See [issues.md](issues.md). |
| `track(name, props, revenue)` | Queue an event, with `Revenue(250000, "NGN")` when it earned money. |
| `screen(name)`, `content(content)`, `tap(x, y, label, dead)` | Report screens, what is on them and taps yourself, for Jetpack Compose. |
| `error(error, fatal, source)` | Report an error. |
| `flush(force)` | Send now. |
| `view.engageSensitive = true` | Keep a view out of screen reading. |

## Unity

The `io.ftengage.sdk` package, Unity 2021.3 and later. It has not yet been run in the Unity editor or on a device.

| Member | Purpose |
|---|---|
| `FtEngageUnity.Init(EngageConfig { PublicKey, Endpoint }, trackScenes)` | Start the client, flush on a timer and follow the app being paused. |
| `Identify(userId, email, phone, traits, marketingConsent, userHash, userHashExpiresAt)` | Link this install to a person. |
| `Track(name, props, screen, revenue)`, `Screen(name)` | Queue events. |
| `RequireConsent`, `SetConsent(granted)`, `RecordConsent(purposes, language)` | Collect nothing until allowed, and keep consent receipts. |
| `SetPush(status, token)` | Register the push permission and token your game obtained. |
| `Logout()`, `Forget()`, `FlushAsync(force)` | Unlink, start over, send now. |
| `TaskStarted(task)`, `TaskFinished(task)`, `TaskFailed(task)` | Say where a task of yours begins and ends. |
| `Chat(chatKey, name, email, userHash, userHashExpiresAt, sockets)` | Support chat as data. The game draws the screen. |

`EngageChat`, from version 0.3.0:

| Member | Purpose |
|---|---|
| `RefreshAsync()` | Open the chat, read what is new and send what is waiting. |
| `SendAsync(text, replyTo, topicId)` | Send a message. It waits in memory while offline. |
| `Messages`, `Conversation`, `Typing`, `Waiting`, `Changed` | What to draw, and when to redraw. |
| `ListenAsync()`, `StopListening()` | Live replies, sealed like other calls. |
| `MarkReadAsync()`, `TalkToPersonAsync()`, `EndAsync()`, `RateAsync(rating, comment)`, `StartNewChat()` | Read marks, handoff, ending and rating. |
| `FeaturesAsync()` | What the project has switched on. |
| `ReactAsync(messageId, emoji)`, `SetMutedAsync(muted)`, `EmailCopyAsync()` | Reactions, muting this chat, an emailed copy. |
| `TicketsAsync()`, `HelpAsync(search)`, `HelpArticleAsync(id)`, `HelpFeedbackAsync(id, helpful)` | Tickets and help articles. |

Chat has no files, voice notes or calls.

## Server libraries

The same calls in each language, with a secret key. See each package's README for the exact signatures.

| Call | Node.js | Python | Go | PHP |
|---|---|---|---|---|
| Send events, batched and retried | `track(events)` | `track(events)` | `Track(ctx, events)` | `track($events)` |
| Identify with consent | `identify({...})` | `identify(install_id, user_id, ...)` | `Identify(ctx, Identify{...})` | `identify([...])` |
| Change one consent | `setConsent(userId, channel, status)` | `set_consent(...)` | `SetConsent(ctx, ...)` | `setConsent(...)` |
| Erase a person | `erasePerson(userId)` | `erase_person(...)` | `ErasePerson(ctx, ...)` | `erasePerson(...)` |
| Report the real reason a request failed | `reportIssue({...})` | `report_issue(kind, ...)` | `ReportIssue(ctx, Issue{...})` | `reportIssue([...])` |
| Back-office session | `portalSession({...})` | `portal_session(...)` | `PortalSession(ctx, ...)` | `portalSession(...)` |
| Read a route | `get(path, query)` | `get(path, query)` | `Get(ctx, path, query)` | `get($path, $query)` |
| Identity hash | `userHash`, `signIdentity` | `user_hash`, `sign_identity` | `UserHash`, `SignIdentity` | `Identity::userHash`, `Identity::sign` |
| Stable event id | `eventIdFrom` | `event_id_from` | `EventIDFrom` | `Identity::eventIdFrom` |
| Stable issue id | `issueIdFrom` | `issue_id_from` | `IssueIDFrom` | `Identity::issueIdFrom` |

## Identity

- `userHash`: proof from your own server that this app session really belongs to `userId`. See "Signed identity" below.
- `userId`: 1 to 128 characters from letters, digits and `_ . : @ + -`.
- `email` must look like an address. `phone` must be international format such as `+2348012345678`.
- `traits` are flat: text up to 200 characters, numbers, booleans or `null` (which removes the trait). Names are lowercase snake_case, at most 30 per call. Names that look like money or secrets (`password`, `token`, `card`, `balance`, `amount` and similar) are rejected.
- `marketingConsent` records the person's choice per channel (`email`, `whatsapp`, `sms`). It is separate from `setConsent`, which controls whether the SDK collects data at all. Only set it from a choice the person actually made. A refusal recorded by your team in the console cannot be reversed by the app.
- Several calls for the same user before delivery are merged into one request. A different user replaces anything still waiting.
- With `requireConsent: true` and no `granted` consent, `identify` sends and stores nothing but the user id. Call it again after consent.
- Delivery follows the same rules as events: registration first, then identity, then events. 400 drops the request. 404 (the server has not seen the install yet), 429, 5xx and network errors keep it and retry with backoff.
- Unlinking needs a server that has `POST /v1/logout`. An older server answers `404` and the SDK treats that as done, so on it the install stays linked to the previous person until someone else identifies.

## Signed identity

The public key is inside every copy of your app, so on its own it cannot prove who someone is. When a project requires signed identity, FT.Engage rejects an identify call whose `userHash` is missing or wrong (`401 identity_unverified`). The SDK treats that as a rejected request and drops it, so a wrong hash never retries.

1. In the console, open People, then Identity security, and copy your project's identity secret. Keep it on your server only. Never put it in the app.
2. When someone signs in, your server computes `HMAC-SHA256(secret, userId)` as lowercase hex and returns it to the app together with the sign-in result.
3. The app passes it along: `engage.identify(userId, userHash: hashFromServer)` in Flutter, `engage.identify(userId, { userHash })` on the web and in React Native, `await engage.identify(userId, userHash: hash)` on iOS and `engage.identify(userId, userHash = hash)` on Android.

```js
import { createHmac } from 'node:crypto';
const userHash = createHmac('sha256', process.env.ENGAGE_IDENTITY_SECRET).update(userId).digest('hex');
```

This plain hash covers the user id only and never stops working until you rotate the secret, so keep it as private as a session token, send it over TLS only, and generate it only after your own sign-in succeeded. Rotating the secret in the console invalidates every hash at once.

### Hashes that expire

A hash can carry a deadline, so a copy that leaks stops working on its own. Your server picks the deadline, signs it into the hash, and returns both to the app:

```js
import { createHmac } from 'node:crypto';
const expiresAt = Math.floor(Date.now() / 1000) + 24 * 3600; // seconds since 1970
const userHash = createHmac('sha256', process.env.ENGAGE_IDENTITY_SECRET)
  .update(`${userId}\n${expiresAt}`) // user id, a newline, then the deadline
  .digest('hex');
```

```dart
await engage.identify(
  userId,
  userHash: hashFromServer,
  userHashExpiresAt: DateTime.fromMillisecondsSinceEpoch(expiresAtSeconds * 1000, isUtc: true),
);
```

FT.Engage checks the signature over the user id and the deadline together, then refuses an expired hash (`401 identity_expired`) and a deadline more than 30 days away. The SDK drops a rejected identify, so an expired hash is not retried. Pick a deadline longer than the longest time the app may be offline before it can send, and call `identify` again with a fresh hash whenever your own session is refreshed. A project can be set to refuse hashes without a deadline once all your apps send one (the console shows this under identity security). `userHashExpiresAt` needs `ft_engage_core` 0.12.0 or later, and a server that understands it; older apps keep working with the plain hash until you turn that switch on.

Calls made with a secret key from your server need no hash.

## Delivery

- Events are stored on the device and sent in batches of at most 50.
- Network errors, 429 and 5xx keep the events and retry with backoff: 5s, 10s, 20s and so on, capped at 5 minutes.
- A 400 or 422 response drops that batch, because retrying cannot fix it.
- Each event has a unique id, so a repeat delivery is counted once by the server.
- The queue holds at most 1000 events and drops the oldest beyond that.

## Errors

Every app SDK refuses to start with anything but a public key.

| Platform | Bad key or endpoint | Bad event name or property |
|---|---|---|
| Flutter | Throws `EngageConfigException` (http is allowed only for localhost) | Throws `InvalidEventException` |
| Web, React, React Native | `FtEngage.init` throws an `Error` | The event or property is dropped |
| iOS | `FtEngage(config:)` throws `EngageError.secretKey` | The event or property is dropped |
| Android | `FtEngageAndroid.start` throws `IllegalArgumentException` | The event or property is dropped |
| Server libraries | Throws a config error before anything is sent | Comes back in `rejected` with its place and reasons |

## Attribution

This section is for Flutter. On the web, React Native, iOS and Android, the link that opened the app is read for you (`autoTrack`, `initEngage`, `FtEngageUIKit.opened` and `FtEngageAndroid.start`), including UTM tags and Meta, TikTok, Snapchat, Google, X and LinkedIn click ids.


Tracking links made in the FT.Engage console send people to the store and, on Google Play, put a click id in the install referrer. After install, the app reads the referrer and reports it, and the server attributes the install to the link.

| Call | What it does |
|---|---|
| `reportAttribution({referrer, appleToken})` | Reports where the install came from. Pass the Google Play install referrer string on Android, or the Apple Search Ads token on iOS (Apple's AdServices `AAAttribution.attributionToken()`). Returns an `AttributionResult` (`attributed`, `source`, `medium`, `campaign`, `method`, `deepLink`, `retry`) or `null` if nothing was sent (no consent, nothing to report, or the network failed, so call it again later). `retry: true` means the server or Apple has no answer yet. An attributed answer is remembered on the device and later calls return it without a request. |
| `trackLinkOpened(Uri)` | Tracks a `link.opened` event with the host and any `utm_source`, `utm_medium` and `utm_campaign` of a link that opened the app. Nothing else from the link is sent. |

The Android, iOS, Flutter and React Native SDKs read these for you once per install, with no app code: the Google Play install referrer on Android and the Apple Search Ads token on iOS 14.3 and later. Turn it off with `installSource: false` in Flutter's `FtEngage.init` or React Native's `initEngage`. On the web there is no install, so nothing is read. You can still call `reportAttribution` yourself, for example with a referrer from another store. Attribution is exact for Google Play links and Apple Search Ads. A link opened on an iPhone and installed from the App Store cannot be tied back to the click.
