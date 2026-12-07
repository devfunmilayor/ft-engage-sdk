# Getting started

This guide is the same for every platform. Pick yours in each step.

## 1. Keys and environments

Each project has a sandbox and a production environment. Sandbox uses `pk_test_` keys and production uses `pk_live_` keys. A key from the wrong environment is rejected by the server with `403 key_environment_mismatch`.

| Key | Where it goes | What it can do |
|---|---|---|
| Public, `pk_...` | Inside your app | Register the device, send events, identify, read in-app messages |
| Secret, `sk_...` | On your server only | Everything a public key can, plus identify without a hash, change consent, erase people, read data and open back-office sessions |

Every app SDK refuses a secret key, and every server library refuses a public key. To limit what a public key can do, see [Limiting a key](keys.md).

## 2. Install and start once

Start the SDK as early as you can, once per app launch. It creates a random install id, registers the device, starts recording lifecycle events and sends `app.opened`.

**Flutter**

```dart
final engage = await FtEngage.init(
  publicKey: const String.fromEnvironment('ENGAGE_KEY'),
  endpoint: Uri.parse('https://engage-api-eeojamjqqa-ew.a.run.app'),
  appVersion: '1.0.0',
);
```

**Web and React**

```ts
import { FtEngage, browserStorage } from '@ft-engage/sdk';
import { autoTrack } from '@ft-engage/sdk/web';

const engage = await FtEngage.init({ publicKey: 'pk_test_...', endpoint: 'https://engage-api-eeojamjqqa-ew.a.run.app', platform: 'web', appVersion: '1.0.0', storage: browserStorage() });
autoTrack(engage);
```

**React Native**

```ts
import { initEngage } from '@ft-engage/react-native';

const { engage } = await initEngage({ publicKey: 'pk_test_...', endpoint: 'https://engage-api-eeojamjqqa-ew.a.run.app', appVersion: '1.0.0' });
```

**iOS**

```swift
let engage = try FtEngage(config: EngageConfig(publicKey: "pk_test_...", endpoint: URL(string: "https://engage-api-eeojamjqqa-ew.a.run.app")!, appVersion: "1.0.0"))
FtEngageUIKit.start(engage)
```

**Android**

```kotlin
val engage = FtEngageAndroid.start(application, EngageConfig(publicKey = "pk_test_...", endpoint = "https://engage-api-eeojamjqqa-ew.a.run.app", appVersion = BuildConfig.VERSION_NAME))
```

The endpoint is the address of the FT.Engage API:

| Environment | Endpoint |
|---|---|
| Sandbox | `https://engage-api-eeojamjqqa-ew.a.run.app` |
| Production | Not open yet. It gets its own address, and the console shows it once your company is on a plan. |

The console's Get started and Keys pages show your project's key and endpoint together, ready to paste. The endpoint must be `https`. Plain `http` is accepted only for `localhost` while you run the API yourself.

## 3. Identify the person

After sign in, link the device to the person in your system. Events from then on carry their user id.

| Platform | Call |
|---|---|
| Flutter | `await engage.identify('user_1001', email: 'ada@example.com', traits: {'plan': 'free'})` |
| Web, React, React Native | `await engage.identify('user_1001', { email: 'ada@example.com', traits: { plan: 'free' } })` |
| iOS | `await engage.identify("user_1001", email: "ada@example.com", traits: ["plan": "free"])` |
| Android | `engage.identify("user_1001", email = "ada@example.com", traits = mapOf("plan" to "free"))` |

On sign out call `logout()`. The device is unlinked on the server, so it stops receiving that person's messages.

If your project requires **signed identity**, your server returns a hash with the sign-in result and the app passes it to `identify` (`userHash`, and `userHashExpiresAt` for a hash that expires). See [signed identity](api.md#signed-identity).

## 4. Consent

If you must ask before collecting anything, start with consent required and record the answer:

| Platform | Start | Record the answer |
|---|---|---|
| Flutter | `FtEngage.init(..., requireConsent: true)` | `engage.setConsent(ConsentState.granted)` |
| Web, React, React Native | `requireConsent: true` | `await engage.setConsent(true)` |
| iOS | `EngageConfig(..., requireConsent: true)` | `await engage.setConsent(true)` |
| Android | `EngageConfig(..., requireConsent = true)` | `engage.setConsent(true)` |

Until consent is granted nothing is collected, queued or sent. Denying clears anything waiting. `forget()` clears the device and starts again with a new install id.

Consent to **marketing** per channel (email, WhatsApp, SMS) is separate. Send it with `identify` (`marketingConsent` in Flutter, `consent` on the web) or from your server.

## 5. Track what matters

Most screens, taps and errors are recorded for you (see [insights](insights.md)). Add your own events for the moments that matter to your business:

| Platform | Call |
|---|---|
| Flutter | `await engage.track('transfer.sent', props: {'method': 'bank'})` |
| Web, React, React Native | `engage.track('transfer.sent', { method: 'bank' })` |
| iOS | `engage.track("transfer.sent", ["method": "bank"])` |
| Android | `engage.track("transfer.sent", mapOf("method" to "bank"))` |

Follow the [event naming](event-naming.md) rules. Names that look like money or secrets are refused on the device and on the server.

## 6. Check it works

Open your project in the FT.Engage console and watch **Live events** while you use the app. The first event also flips the console's first-run page to the live feed.

- Events are stored on the device and sent every 30 seconds, when 50 are waiting, and when the app goes to the background.
- With Flutter you can also run the mock server in this repository, `dart run example/tool/mock_server.dart`, and the example app.
- Installs shows which SDK version each device runs, and flags older ones with what they miss.
