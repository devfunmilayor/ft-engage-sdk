# Session replay

From 0.17.0 replay shows **the real screen** people saw, on every platform, with everything personal painted over **on the device** before a frame is encoded. It is off unless you turn it on, the project must allow it in the console, and taps are not recorded.

| Platform | How a frame is taken | Turn it on |
|---|---|---|
| Flutter | The app's pixels, from a repaint boundary that `EngageInsights` adds | `FtEngage.init(..., replay: const ReplayConfig())` |
| Web and React | A masked snapshot of the page (`application/vnd.ft-engage.dom+json`), rebuilt by the console in a sandbox where no script runs | `FtEngage.init({ ..., frames: {} })` with `autoTrack` |
| React Native | The native capture module that ships with `@ft-engage/react-native` (iOS and Android) | `initEngage({ ..., frames: {}, unmetered })` |
| iOS | The key window's pixels | `config.frames = FrameConfig()` before `FtEngage(config:)`, then `FtEngageUIKit.start` |
| Android | `PixelCopy` of the window (drawing on Android 7 and older) | `EngageConfig(..., frames = FrameConfig())`, then `FtEngageAndroid.start` |

## What is painted over

Default-deny, on the device, before anything is encoded:

- every text input, password field, PIN or OTP box, text area and select, on every platform;
- anything you mark sensitive: `EngageSensitive` in Flutter and React Native, `data-engage-sensitive` on the web, `view.engageSensitive = true` on iOS and Android;
- web views, iframes, video, maps, camera previews and canvases;
- any visible text that holds personal data: an email, a phone, account or card number, an amount of money, an ID number. Flutter, the web and Android read the text from the view tree (on Android, Jetpack Compose text through its semantics; a Compose area that cannot be read is covered whole). iOS also runs Apple's on-device Vision text recognition, so text SwiftUI or React Native draws is found too.

Privacy levels (`level`): `inputs` (the default, the list above), `text` (all text too), `structure` (all text and images too).

A frame whose masking fails, or takes longer than its budget, is dropped and never sent. Every frame carries the masking version for audit.

## When frames are taken

- when a screen appears;
- when its content meaningfully changes, at most once a second and 20 times per screen visit, skipping near duplicates;
- the moment an error is shown, with the error's masked words, together with the clean frame taken just before it.

## Data use

Error frames are sent at once on any network. Every other frame waits for Wi-Fi or a wired network unless you set `everythingOnMobileData`, and one device sends at most 2 MB of frames a day (`dailyBytes`). In React Native, pass `unmetered` from `@react-native-community/netinfo` (`() => state.type === 'wifi'`); without it only error frames are sent. On the web, a desktop browser counts as unmetered and a phone browser only when it reports Wi-Fi.

## Older SDKs

Before 0.17.0, Flutter recorded wireframes: rectangles with a kind and a colour, and masked words. The console still plays those recordings. The rest of this page describes them.

## What is recorded

A replay is a list of timed events:

- **Screens**: the name of each screen, cleaned the same way as insights.
- **Snapshots**: the layout of the screen as a list of rectangles. Each has a kind and a position and size in logical pixels: `t` text (only the size of the block), `i` image (only a box), `b` something tappable, `f` a text field (a box, and its text only when you turn that on, see below), `x` a coloured area (with its colour) and `m` a masked area. At most 250 rectangles, taken when a screen appears, shortly after a tap, and when scrolling stops, never more than once a second and at most 40 per screen visit.
- **Taps**, with their position and whether they were dead or part of a rage burst.
- **Scroll** position and page height.
- **Marks** for the app going to the background and coming back, and for a text field being tapped.

## What is never recorded

Text on screen is carried as masked words from 0.14.0 (`ReplayConfig(captureScreenText: false)` turns that off). Never what someone typed, unless you opt in below. No pixels: images are empty boxes, and there are no screenshots. A text field is a box and the keyboard is not recorded. Because a snapshot is built from rectangles, a replay cannot show a name, a number or a message even by accident.

## Showing what people type in safe boxes (opt in)

Set `ReplayConfig(captureFieldText: true)` and a snapshot also carries the text of a field, but only when every one of these holds:

- The box is not obscured (a password box) and does not turn off suggestions and autocorrect (the usual setup for PIN and secret boxes).
- Its keyboard is not number, phone, date, visible password or none (custom PIN pads).
- Its label, hint and helper text, and its autofill hints, do not mention a password, PIN, passcode, security or verification code, OTP, card, CVV, account, IBAN, routing or sort code, SSN, BVN, NIN, tax, balance, amount, salary, token, secret, key, passport or licence, a security answer, and similar words, and it is not a postal address, phone number or birthday.
- Its value is not a card number (13 to 19 digits that pass the card checksum). Runs of five or more digits are replaced with dots, and at most 80 characters are kept.
- It is not inside `EngageSensitive`.

The server checks the same things again and drops or masks anything that slips through, including from an older SDK. This is a deny list, so name your own sensitive boxes clearly or wrap them in `EngageSensitive`. Capturing text is a privacy choice: tell your users, and consider leaving it off in production until your legal team agrees.

## Which boxes people use (always on with insights)

With insights on, leaving a text box sends a `form.field` event with the box's name (made from its label, for example `email`), whether it was `filled` or `empty`, a length bucket (`0`, `1-4`, `5-12`, `13+`), how many milliseconds it was focused, and `masked: true` when it is a sensitive box. It never contains what was typed. Turn it off with `InsightsConfig(forms: false)`.

Wrap anything private in `EngageSensitive`. Inside it the snapshot has one masked block and nothing else, and taps inside it are left out.

The layout itself still shows which screen someone was on and roughly what state it was in (for example, an error banner is a coloured box), so replay is not anonymous, and it follows consent: with `requireConsent: true` nothing is recorded until consent is granted, withdrawing consent throws away what is waiting, and `forget()` does the same.

## Delivery

Chunks of up to 100 events or about 120 KB are sent every 10 seconds, when the app goes to the background, and when a session ends. They are held in memory only. If the network is down the newest 20 chunks wait and are retried, and anything not sent when the app is killed is lost. Nothing about replay is written to the device.

`sampleRate` decides per session. A session left out records nothing.

## Limits

At most 5000 events per session. A session is the same session as in insights (a gap of 30 minutes starts a new one).
