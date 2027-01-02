# Changelog

## 0.45.2

- A queued chat message stays with its own chat and is no longer sent into whichever chat is open when the network returns.
- A late server reply no longer puts the customer back in a chat they left, and a slow search no longer replaces newer results.
- Needs ft_engage_core 0.45.2.

## 0.45.1

- Messenger: a refused chat list stays on one screen that says why, with Try again. It no longer flickers to a dead "Sign in to chat" screen.
- Messenger: a chat list that fails to load no longer says there are no chats.
- Cached chats and unsent messages now belong to the user who wrote them and are cleared when the user changes.
- A refused send gives the real reason instead of "Chat is paused".
- Needs ft_engage_core 0.45.1.

## 0.45.0

- Messenger: the help articles your team published fill the Help tab, with search and a way to say whether an article helped. A help source you pass is still used instead.
- Messenger: customers pick one of the project's topics before a new chat, which places it in the right queue. Topics you pass in the options are used instead.
- Messenger: one chat can be muted on its own.
- Messenger: a signed in customer can have a chat emailed to them (Email me a copy).
- All four are off unless the project switches them on, and need a server with these endpoints.
- `EngageHelpArticle` has a `body`.
- Needs ft_engage_core 0.45.0.

## 0.44.0

- Messenger: customers see the tickets the team raised on their chats, with status, expected time, history and a way back to the chat.
- Customers can react to a message and see the team's reaction. Messenger only.
- Needs a server with these endpoints, and the project switches Tickets and Reactions, which are off by default.
- The call card in a chat says how the call went (missed, declined, cancelled or not answered).
- Messenger: pinned chats stay right in the two pane layout and are kept for each signed in person.
- Messenger: search inside a chat now marks the words, counts matches and can look further back.
- A picture, voice note or file that is being sent shows how much has gone. Not shown on Flutter web.
- Needs ft_engage_core 0.44.0.

## 0.43.0

- `EngageMessenger.open` opens the new messenger: chats, calls, updates and help, a new composer, voice calls, screen sharing with a red stop bar, and a short walkthrough. Phone and tablet, light and dark. `EngageChatScreen`, `EngageSupportChat` and `EngageInbox` work as before. The messenger needs a server with the messenger endpoints; the older chat screens work with the server you have.
- Nothing on the messenger, its sheets or its call card is read as screen text, and a tap there carries no words.
- The bar shown while sharing the app is now a full width red bar, and the team can highlight part of the screen.
- Chat: an upload or message the server refuses for good (for example attachments switched off) is marked failed and no longer blocks what is queued behind it.
- A new project setting, off by default, masks names and addresses in screen text more strictly. While it is off, screen text, tap labels, field names and list rows are read and masked as before. While it is on, an address drops the whole piece of text and any capitalised word that is not a common interface word is covered (so product names, places and unusual words are covered too, and apps written in other languages will show little screen text), and words in list tiles, data tables and built lists and grids are not read. Until a new install has read the setting it sends no screen contents, so deploy a server with `GET /v1/sdk/settings` before shipping this.
- `taskStarted`, `taskFinished` and `taskFailed` say where a task of yours begins and ends, so the console can show where people stop in it. Name the task, never the person or what they typed.
- Needs ft_engage_core 0.43.0.
- Each part of an in-app message (heading, text, picture, button, divider, spacer, rating, countdown, code) can have its own width, height and space above, chosen in the console. No part's size changes another's. A part is never wider than the screen, and words in a fixed height scroll. Messages without these sizes are drawn as before. Needs the matching ft_engage_core release.

## 0.42.0

- Names of people are masked on the device whether or not Edge AI is on, using a small model carried in the package: in screen titles, texts, button labels, field names, errors, dialogs, tap labels, error explanations and crash report messages. A single name that does not follow a greeting can still be missed. Needs ft_engage_core 0.42.0.
- What is said on the SDK's own chat screens (`EngageChatScreen`, `EngageSupportChat` and previous chats) is no longer read as screen text.

## 0.41.0

- Inbox cards: `EngageInbox` draws up to two buttons, a category, a pin and an expiry. A tapped button calls `onOpen` with the button link as the message `deepLink`.
- Messages can be sized from the console: width and height as a share of the safe screen with limits in points, corner radius, padding, position and picture fit, with separate values for wide screens. Messages without a size draw as before. Slots follow it too.
- Attention limits from the console are kept on the device: the daily pop-up limit, screens where nothing shows (also `engage.inApp?.sensitiveScreens`), and promotions held after a failed payment. Needs the core release with this change.
- In-app messages set to show when the app opens now show at launch. Before, one that came due before the app drew its first screen was lost, and one that arrived just after opening waited for another start. The lost message also held the screen, so no other in-app message showed until the app was started again. Needs the core release with this change.
- A failed read of the messages is tried again at the next chance instead of after five minutes.
- A push source that implements `PushReceipts` is listened to from `FtEngage.init`, so arrivals and taps are reported without starting a tracker. Needs the core release with `pushReceived`.

## 0.40.0

- A held-back (holdout) message no longer blocks the pop-ups behind it on the same event. Needs the core release with this change.
- In-app messages, banners and slots draw the font, weight, size, spacing and italic set in the console, and `EngageInbox` draws the inbox ones. A named font must be one your app ships. Sizes still follow the person's text size. Needs the core release that has `InAppFont`.
- Replay privacy: a touch on a PIN pad, a secure field or a sensitive area is kept as that area only (`zonetap`), once when entry starts and once when it ends. No key, position, label or keypad digit leaves the device. Touches elsewhere on the same screen are now recorded.
- New `EngageSecureEntry` for custom PIN pads. `EngageVisible` shows amounts but no longer reveals card, account, email or phone numbers in text. Screen sharing reads keyboard and autofill hints.
- Hidden pages, tabs, offstage and scrolled-away widgets no longer leave boxes on the screen.
- Replay masking: hidden values are replaced by placeholders in the shape of what was there, in place of dark boxes, and amounts of money are hidden unless the project switches them on. Needs a server that accepts `masks` and `zonetap` (deploy the server before shipping this).
- Dates with times and number ranges are no longer covered.
- In-app messages set to match your app take your `Theme` or `CupertinoTheme`, light or dark, and fit the window: alignment, columns, tablet and landscape sizes, right-to-left, text up to 200% and corrected contrast. Messages saved without the setting are drawn as before.
- New `EngageInApp(design: EngageDesign(...))` for what `Theme` does not say.
- The app's brand colours, type and shape are sent for console previews, never a setting of the person's. `FtEngage.init(shareDesign: false)` turns it off.
- The server is told that this SDK can draw these designs and slots.
- New `EngageSlot(engage: engage, id: 'home_top')`: a place inside your screens that the console fills with a banner or a carousel. Slot messages never pop up, a closed one stays closed, and a message fetched earlier is there on the first frame. The slot's id, screen and size are reported to the console, within consent.

## 0.39.0

- Chat, calls and inbox are tied to this device: the SDK makes a secret, keeps it with the install id and sends it with its requests, so a key and an install id are no longer enough to read them. `engage.chat` passes it for you.

## 0.38.0

- Replay shows the real screen: only sensitive values are painted over (passwords, PINs, codes, BVN, NIN, SSN, SIN, card, account and ID numbers, emails and phone numbers). Names and amounts are now visible; use `PrivacyLevel.inputs` for the old behaviour.
- Replay shows taps and swipes. Frames are taken more often and on any network, up to 30 MB a day.
- Support chat: a chat screen left open in the background no longer stops reply notifications, and `EngageChatScreen.openFromPush` opens the right chat from a tapped notification, even one that launched the app.
- In-app events are sent at once.
- Replay pictures every new screen, even one that follows another within half a second.
- A refused identity hash no longer holds back the events queued behind it: the device carries on anonymously and `onIdentityRefused` says why.
- `FtEngage.init` takes `requireSealed` and `pinnedServerKeys`, both off by default.
- A successful reply that is not sealed is now refused and the call is tried again.

## 0.37.1

- Sends the phone's own time zone name (such as `Africa/Lagos`) so the platform can place the install in the right country. Before, only an hour offset was sent, and installs could be placed by their language setting instead.

## 0.37.0

- Replay pictures are no longer lost. They go on mobile data as well as Wi-Fi, wait for the next day when over the daily budget (now 12 MB), are tried again when the install is not yet known, retry on their own every 30 seconds, and a failed error picture is kept. Pictures are sharper: 480 px wide, up to 40 a visit. Needs a platform version that accepts pictures up to 650 KB.

## 0.36.0

- Registration sends when the phone says the app was installed and last updated, so the console can tell new installs from updated ones. Needs a platform version that accepts the two dates.

## 0.35.0

- The chat is redesigned. It opens as a popup card that rises in with a soft spring and a dimmed backdrop, on a tablet or the web as a floating card. Text is set in FT.Engage's Outfit font, bundled with the package, in calmer sizes. Pass `fontFamily` to `EngageChatScreen` to use your own font.
- The message box is a rounded field that glows when focused, with a round attach button and a smaller send button. New messages settle in with a short animation.
- Documents in the chat are cards you can tap to open (PDF, Word, Excel, PowerPoint and text), with a clear message if one cannot be opened.
- Voice notes have a speed pill that steps through 1x, 1.25x, 1.5x and 2x.
- Previous chats is now a full screen that rises in and lists every finished chat, not a bottom sheet of the first twenty.
- When a message uses foul language the customer sees a warning, and a strict warning once it keeps happening.
- Pressing call while the team is already calling picks that call up.

## 0.34.4

- Kept in step with `ft_engage_core` 0.34.4.

## 0.34.3

- The chat screen now asks the customer when the team wants to see their screen, even when the app has not wrapped itself in `EngageScreenShare`. Before this the request never showed and the customer could not share. Wrapping the app once with `EngageScreenShare` still lets the share carry on after they leave the chat.

## 0.34.2

- Kept in step with `ft_engage_calls` 0.34.2.

## 0.34.1

- `EngageVisible`: wrap a field that holds nothing personal, such as a country or language picker, and it shows in recordings and screen pictures instead of being covered. Password and obscured fields, and text that looks like an email, phone or card number, stay covered.

## 0.34.0

- Reads the phone model natively (`iPhone 15`, `Google Pixel 8`, or the model code) and sends it when the install registers. The console shows it on installs and people.

## 0.33.0

- `engage.track(..., revenue: Revenue(250000, 'NGN'))` for events that earned money.

## 0.32.5

- The attach, message and send buttons now sit inside one rounded input at the same height, and stay at the bottom as the message grows. A call shows in the chat history.

## 0.32.4

- Version bump with the Dart SDK: the chat can carry the customer's name and email.

## 0.32.3

- Version bump with the Dart SDK: Flutter web socket fix.

## 0.32.2

- Previous chats: the chat menu has a Previous chats entry when the customer has finished chats. It lists them and opens one to read, read-only.

## 0.32.1

- Version bump with the Dart SDK, which fixes the chat's live socket.

## 0.32.0

- `EngageChatScreen(onCall: ...)` and `EngageChatScreen.open(context, chat, onCall: ...)` put a Call button in the chat header.

## 0.31.1

- Session replay now works whatever the app calls its routes. A route with no name is named from its page key (go_router paths) or from the class of its page widget, and with neither the default `app` screen is used.
- Chat: the voice note timer no longer outlives the screen (it threw a null check and a setState after dispose error every quarter second), and a recorder that cannot start leaves the composer clean.
- Chat looks refreshed: solid accent bubbles for your own messages with readable time and read ticks, rounder shapes, a softer shadow.

## 0.31.0

- The chat screen can send documents (PDF, Word, Excel, PowerPoint, CSV, text, up to 10 MB) from a new Document choice in the attach menu, and shows the right icon for each. Adds the `file_picker` dependency.

## 0.30.0

- Calls to the API are sealed (ECDH P-256, HKDF, AES-256-GCM) through one endpoint, with the path, query, key and body inside, when the server has a key. Turn it off with `encrypt: false`. Live sockets are sealed too.

## 0.29.0

- Registration sends the app's package name (Android) or bundle id (iOS) as `appId`, read natively, unless you set `appId` yourself.

## 0.28.0

- Deferred deep links. `engage.handleLink(Uri)` reports a universal link or app link and finds out where it leads; `engage.deepLinks` and `engage.onDeepLink((link) => ...)` deliver each link once, including the link that led to the install (`link.deferred`). A link that arrives before you listen is handed over when you do. `trackLinkOpened` still works.
- On an iPhone first open with no Apple Search Ads token, the SDK asks FT.Engage for a probable match by network and OS version, once. Matches are labelled `link.confidence == 'probable'`. Turn it off with `FtEngage.init(probableMatching: false)`. Android sends only the Play install referrer.
- Links that could not be reported offline are tried again on the next start, for up to a day.

## 0.27.0

- `EngageInApp` draws every version 2 design: card, banner, sheet, full screen, carousel (swipe and page dots), tappable image, with the console's colours, corner radius, overlay, animation and close button, in light and dark, and without animation when the person asked for less motion.
- New `onEngageAction`, asked first about screens, links, the chat and push permission (return `true` when handled); the SDK closes, pages, copies codes and tracks events itself. New `onCustom` draws messages with a custom design while taps are still counted (`EngageCustomMessage.tapped()`, `.dismiss()`).
- The older `onAction(Uri)` still works and is deprecated. Screens now reach it too, as `Uri.parse('/route')`; before, a link without a scheme was dropped without a word.
- `engage.registerScreens([EngageScreen(route: '/cards', name: 'Cards')])` lists your app's screens in the console, and is retried when the app comes back to the front.


- The chat screen uses the colours from the console (Support → Settings → Chat), in light and dark mode, with readable text on any brand colour.
- In a chat with a person, the header shows that rep's photo, name and "Online"; while the AI answers, an "AI assistant" badge. Rep messages show a small photo, and "joined" lines show the photo too.
- "Chat notifications" switch in the chat menu.

## 0.25.0

- Chat v2: `engage.chat(chatKey)` and `EngageChatScreen.open(context, chat)`, a ready-made chat screen with swipe to reply, photos (camera or gallery, shrunk on the phone), voice notes with a live meter and 1x/1.5x/2x playback, read ticks, typing, offline and back online banners, locked ended chats and an animated emoji rating.
- The plugin reports screenshots and screen recordings while the chat is open (iOS; Android 14+ and 15+, which add the `DETECT_SCREEN_CAPTURE` and `DETECT_SCREEN_RECORDING` permissions) and can block them on Android with `FLAG_SECURE`.
- New dependencies: `record`, `just_audio` and `image_picker`.
- Screen sharing: wrap your app in `EngageScreenShare(chat: chat, child: …)`. When the team asks and the customer agrees, masked pictures of the app (masked like replay) are sent while the screen changes, with a consent card, a sharing bar with Stop on every screen, and a ring where the agent points.

## 0.23.0

- `EngageSupportChat`, a ready support chat screen: the AI agent answers first, "Talk to a person" hands over to the team, and replies arrive live while the screen is open. `FtEngage.init(liveEndpoint:)`.

## 0.24.0

- Calls (ft_engage_calls): the side that answers now sends the offer, so calls connect.
- The package is now a plugin with a small Android and iOS side. On start it reads the Google Play install referrer or the Apple Search Ads token once and reports it, so installs from FT.Engage links and Search Ads count toward the right campaign without app code. Turn it off with `FtEngage.init(installSource: false)`.

## 0.22.0

- `FtEngage.init(pushButtons: true)` for apps that draw notifications and their buttons themselves.

## 0.21.0

- `EngageInbox`, a ready-made App Inbox list: unread marks, images, tap to open the deep link, swipe to remove, pull to refresh.
- `FtEngage.inbox()`, `markInboxRead(ids)` and `removeFromInbox(ids)`.
- Requires `ft_engage_core` 0.21.0.

## 0.20.0

- `FtEngage.recordConsent` for NDPA consent receipts.
- Requires `ft_engage_core` 0.20.0.

## 0.19.0

- `FtEngage.init(integrity: true, integrityToken: ...)` and `checkIntegrity()`: rooted and jailbroken phones, emulators and simulators, hooking libraries and debug builds, read from Dart, with the Play Integrity or App Attest token your plugin gives.
- Requires `ft_engage_core` 0.19.0.

## 0.18.0

- `FtEngage.init(ai: true)` turns on Edge AI: screen kind, error meaning in English, Pidgin, Yoruba, Hausa and Igbo, names masked on the device, and help when someone is stuck, even offline.
- `explain(message)` turns an error into plain words with a model you pass, or the project's prepared help.
- Requires `ft_engage_core` 0.18.0.

## 0.17.0

- Replay records the real screen: frames on screen change, content change and errors, plus the clean frame before an error. Text inputs, secure fields, `EngageSensitive` areas, platform views, video and any text holding personal data are painted over before encoding; masking that fails or runs late drops the frame.
- Uses `connectivity_plus` to send non-error frames on Wi-Fi only.
- Requires `ft_engage_core` 0.17.0.

## 0.16.0

- `FtEngage.reportIssue` reports a problem the person just hit and fetches any reply at once, so it shows in the app within seconds. See docs/issues.md.
- Requires `ft_engage_core` 0.16.0.

## 0.15.0

- `EngageInApp` places each message at the top, middle or bottom, and draws its image, title, text and button in the order set in the console. Messages without these fields look as before.
- Requires `ft_engage_core` 0.15.0.

## 0.14.0

- Screen understanding: while a screen is open, `EngageInsights` reads what is on it in words (the app bar title, visible text, buttons, form fields and whether they are filled, errors under fields or in dialogs, snack bars and banners, counts of images and list items) and sends it as `screen.changed` when it meaningfully changes. Field values are never read. Covered routes, hidden widgets and `EngageSensitive` areas are skipped, and emails, amounts of money and runs of four or more digits are masked on the device. `readScreen()` is exported. `InsightsConfig(screenContent: false)` turns it off.
- Errors people see: each new error shown under a field, in a dialog, snack bar, banner or in the theme's error colour is sent once as `ui.error_shown` with where it appeared and its masked message.
- Crash and error reporting: Flutter framework errors and uncaught errors are sent as `app.error` with the type, masked message, the app's own stack frames, a stable signature for grouping and the trail of what the person did just before. Existing handlers such as Crashlytics or Sentry still run. The same error is reported at most once a minute and 25 times a session. `InsightsConfig(errors: false)` turns it off.
- Replay frames carry the masked words of text on screen, so a replay reads like the app. `ReplayConfig(captureScreenText: false)` keeps the old boxes-only frames.
- Requires `ft_engage_core` 0.14.0.

## 0.13.0

- In-app messages: `EngageInApp` draws cards and banners from the console when their trigger event happens, and reports `inapp.shown`, `inapp.clicked` and `inapp.dismissed`. `FtEngage.init` takes `inAppMessages` (on by default).
- Sessions: `session.started` and `session.ended` are sent automatically. `FtEngage.init` takes `sessionTimeout` (30 minutes by default, `null` turns sessions off).
- With `ReplayConfig(captureFieldText: true)` a replay snapshot carries the text of text boxes that pass the safety rules, never password, PIN, code, card, account, balance or amount boxes.
- Leaving a text box sends a `form.field` event with the box name, filled or empty, a length bucket and time spent, never the value (`InsightsConfig(forms: false)` turns it off).
- Taps carry a `label` and `role` read from the control's accessibility label, tooltip or button text, never from list rows, text boxes or `EngageSensitive` areas, and dropped when it looks like money, contact details or a name.
- `FtEngage.init` takes `timezone`, an IANA name such as `Africa/Lagos`. The device registration now sends an IANA time zone instead of an abbreviation such as `WAT`, which the server could not use to time messages to the local hour.
- Requires `ft_engage_core` 0.13.0.

## 0.12.0

- `FtEngage.identify` takes `userHashExpiresAt` (requires `ft_engage_core` 0.12.0).

## 0.11.0

- `FtEngage.reportAttribution` and `FtEngage.trackLinkOpened` (require `ft_engage_core` 0.11.0).

## 0.10.0

- `FtEngage.logout()` unlinks the install on the server (requires `ft_engage_core` 0.10.0).

## 0.9.0

- `FtEngage.init(appId: ...)` names the app (a bundle id or package name is a good choice). Requires `ft_engage_core` 0.9.0.

## 0.8.0

- `PushChanges` and `PushPermission` are optional extras for a `PushSource`. A source that implements `PushChanges` makes the plugin register again when the token or permission changes, and `FtEngage.requestPushPermission()` asks through a source that implements `PushPermission`.

## 0.7.0

- Session replay, off unless you pass `replay: ReplayConfig()` to `FtEngage.init`. It records a wireframe of each screen (boxes, kinds and colours, no text, no images) with the taps and scrolling on it. `EngageSensitive` areas are drawn as masked blocks and their taps are left out. Requires `ft_engage_core` 0.7.0.

## 0.6.0

- Dead taps are confirmed before they are reported: after a tap that looks dead the plugin waits 400 ms and drops the flag if the app navigated, scrolled, moved focus or drew a new frame, unless the screen was already animating continuously. Requires `ft_engage_core` 0.6.0.
- Scroll metrics are read as soon as a page lays out, so even taps before the first scroll know the page height.

## 0.5.0

- Opt-in behaviour insights: pass `insights: InsightsConfig()` to `FtEngage.init`, wrap the app in `EngageInsights`, and add `engage.navigatorObserver` to your navigator. Captures taps (with dead taps), rage taps, screens and scroll depth. `EngageTarget` names a part of the screen and `EngageSensitive` excludes one. Requires `ft_engage_core` 0.5.0.

## 0.4.0

- `identify` accepts `userHash`. Requires `ft_engage_core` 0.4.0.

## 0.3.0

- `identify` accepts email, phone, traits and marketing consent, and there is a new `logout()`. Requires `ft_engage_core` 0.3.0.

## 0.2.0

- Storage is now Hive CE with AES-256 encryption. The key is kept in the platform keychain or keystore. `shared_preferences` is no longer used.
- `FtEngage.init` takes `storage:` instead of `store:`.
- Data saved by 0.1.0 in shared preferences is not migrated.

## 0.1.0

- Identity, offline queue with persistence behind `KeyValueStore`, batching (at most 50), retry with capped exponential backoff, consent state, `Transport` and `Clock` interfaces.
- Client-side rejection of financial-looking property keys.
- `forget()` clears local identity and the queue.
