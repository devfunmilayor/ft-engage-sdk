# Privacy and data collected

This page covers every app SDK: Flutter, web and React, React Native, iOS and Android. They send the same events with the same masking, because they follow one [protocol](PROTOCOL.md). Where a platform differs, it says so.

## What the SDK sends

Every request carries the public key in an `Authorization` header and a JSON body.

**Device registration** (`/v1/register`): install id (random, created on first run), platform (`ios`, `android` or `web`), SDK version, app version if you pass it, timezone name, locale, push permission status, and the push token only when push is granted.

**Events** (`/v1/events`): event id, event name, install id, the user id if you called `identify`, the screen if you pass one, the time, and the properties you pass.

**Identity** (`/v1/identify`): only when you call `identify`. It carries the install id, the user id, and whatever email, phone, traits and marketing consent you pass. Until it is delivered, the email and phone sit in the on-device storage, which the Flutter plugin encrypts. After delivery they are removed from the device.

**App look** (`/v1/app-look`, Flutter, web, React, React Native, iOS and Android): how your app looks, so the console can preview messages in it: the theme's colours for light and dark, font family names, body text size, corner radius and button height, whether each was read or declared, with the install id, platform, SDK version, app version if you pass it and whether it is a release build. Sent when it changes, at most once a day, within the consent setting. It never carries text scale, contrast, bold text, reduced motion, direction, window size or anything on screen, and nothing is read while high contrast is on. Turn it off with `shareDesign: false`.

**Slots** (`/v1/slots`, Flutter, web, React, React Native, iOS and Android): if your app has slots, their ids, the screen each is on and its size, with the install id, platform and SDK version, so the console can offer them. Sent within the consent setting. Nothing about the person or anything else on screen is sent.

**Behaviour insights** (only if you turn them on, see `docs/insights.md`): screen names, tap positions as fractions of the screen, whether a tap looked dead, scroll depth and a random session id, sent as ordinary events. From 0.14.0 also what is on each screen in words (title, visible text, button labels, field names and whether they are filled, errors shown) and crash reports with the app's own stack frames and the last few steps. Field contents are never read for this. Names of people are masked on the device with a small model in the SDK, with or without Edge AI. It masks two names together or a name after a greeting, so mark views that must never be read as sensitive. On the web, paragraphs, list rows and table cells are not read as screen text. What is said on the SDK's own chat screens is never read as screen text.

**Session replay** (only if you turn it on, see `docs/replay.md`): from 0.17.0 masked frames of the real screen when it appears, changes or shows an error, with screen names and app state marks. Inputs, password fields, sensitive areas, web views, video and any text holding personal data are painted over on the device before encoding, and a frame whose masking fails is dropped. Taps are not part of replay. Error frames go at once; others wait for Wi-Fi, up to 2 MB a device a day. SDKs before 0.17.0 sent wireframes of rectangles instead.

## What it does not do

- No advertising id, no device fingerprinting, no contacts, no location, no clipboard.
- No automatic collection of personal data. User ids and properties are only what your app passes in.
- Money data and secrets cannot be sent: property keys that look like money, PINs, passwords, tokens, cards or accounts are refused.

The server necessarily sees the network address of each request. The SDK does not put it in the payload.

## Text boxes

By default nothing typed is read. Two optional things exist, both for text boxes: `form.field` events (box name, filled or empty, a length bucket and time spent, never the value) when insights are on, and, only if you set `ReplayConfig(captureFieldText: true)`, the text of boxes that pass a strict check. Password, PIN, security code, card, account, balance and amount boxes are never read. See the replay guide for the exact rules.

## What a tap says

Each tap event can carry a `label` and a `role`, so the platform can say "Tapped Wallet" instead of "ui.tap". The label is read from a control's own accessibility label or tooltip, or from the text inside a button. It is never read from list rows, text fields or anything inside `EngageSensitive`. A label is dropped if it is longer than 32 characters, contains three or more digits, a currency symbol, an at sign or a link, or looks like a person's name. Give a control a clear `Semantics(label: ...)` when you want a better name.

## Consent

With `requireConsent: true` nothing is collected until consent is granted: `setConsent(ConsentState.granted)` in Flutter, `setConsent(true)` on the web, in React Native, iOS and Android. Denying consent clears the queue.

## Consent receipts (NDPA)

The Nigeria Data Protection Act puts the burden of proving consent on you. `recordConsent` records each choice a person makes, such as `{ analytics: true, marketing_email: false }`, as a consent receipt on FT.Engage: what they chose, when, how, and which version of your notice they saw. Each receipt comes back with a link the person can open. Offline, the choices are kept on the device and sent with the next flush. Marketing channels use the purposes `marketing_email`, `marketing_sms`, `marketing_whatsapp` and `marketing_push`, which also change the person's marketing consent.

| Platform | Call |
|---|---|
| Flutter | `engage.recordConsent({'analytics': true})` |
| Web, React, React Native | `engage.recordConsent({ analytics: true })` |
| iOS | `await engage.recordConsent(["analytics": true])` |
| Android | `engage.recordConsent(mapOf("analytics" to true))` (off the main thread) |

On the web, `mountConsentBanner(engage, { organisation, purposes, policyUrl })` from `@ft-engage/sdk/web` shows a cookie and tracking banner that follows the GAID (Article 19): at the top of the page without scrolling, Accept all and Reject all with equal weight, a choice per purpose, the organisation responsible, a link to your policy, and a function to reopen it so people can change their mind. Each choice is recorded as a receipt, and with `requireConsent` it also turns collection on or off.

## Forgetting a user

`forget()` clears the stored install id, user id, consent, pending registration, pending identity and the event queue, then creates a new random install id. It does not delete data already stored on the server. Use your FT.Engage project's deletion process for that.

## Local storage

| Platform | Where state is kept |
|---|---|
| Flutter | Hive CE boxes, encrypted with AES-256 by default (below) |
| Web | `localStorage`, under keys starting `ft_engage.` |
| React Native | AsyncStorage, under keys starting `ft_engage.` |
| iOS | `UserDefaults`, under keys starting `ft_engage.` |
| Android | `SharedPreferences` |

The Flutter plugin stores state on the device with Hive CE, in two boxes: `ft_engage_state` (install id, user id, consent, pending registration, pending identity) and `ft_engage_queue` (events waiting to be sent).

Both boxes are encrypted with AES-256 by default. The encryption key is random, created on first run, and kept in the platform keychain (iOS) or keystore (Android) through `flutter_secure_storage`. If the key is lost, for example after restoring a device backup, the SDK starts with empty boxes instead of failing.

Pass `storage:` to `FtEngage.init` to use your own storage, or call `HiveStorage.open(encrypt: false)` to turn encryption off. Storage is removed when the app is uninstalled.

## Screen text and masking

Every app SDK masks the same way, on the device, before anything is queued. To keep something out completely, mark it sensitive: `EngageSensitive` in Flutter, the `data-engage-sensitive` attribute on the web, and `view.engageSensitive = true` on iOS and Android.


Screen text, error messages and crash messages are masked on the device before they are queued: email addresses become `•••@•••`, amounts of money such as `₦12,500.00` or `USD 40` become `₦•••`, and any run of four or more digits (account, card and phone numbers, codes) becomes dots. Short numbers such as "Step 2 of 3" stay readable. The FT.Engage server applies the same masking again on arrival. Anything inside `EngageSensitive` is never read, so wrap balances, statements and personal details you do not want described. Turn it off with `InsightsConfig(screenContent: false, errors: false)` and `ReplayConfig(captureScreenText: false)`.
