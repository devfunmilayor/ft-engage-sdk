# FT.Engage SDK

Open-source SDKs for [FT.Engage](https://ft-engage-docs-5042.web.app), a lifecycle and engagement platform for apps. Add one to your app to record installs, screens, taps, errors and sessions, link the device to the person using it, and receive push and in-app messages. Add a server library to your backend to send the events your app cannot see.

Every SDK speaks one [protocol](docs/PROTOCOL.md), checked against the same [JSON Schemas](packages/contracts), so FT.Engage reads every app the same way whatever it is built with.

## Pick your platform

### Apps

| Platform | Package | Install | Guide |
|---|---|---|---|
| Flutter | `ft_engage_flutter` 0.44.0 | `flutter pub add ft_engage_flutter` | [Flutter](#flutter) |
| Web and React | `@ft-engage/sdk` 0.44.0 | `npm install @ft-engage/sdk` | [packages/js](packages/js/README.md) |
| React Native | `@ft-engage/react-native` 0.44.0 | `npm install @ft-engage/react-native @react-native-async-storage/async-storage` | [packages/react-native](packages/react-native/README.md) |
| iOS (Swift) | `FtEngage` | Swift Package Manager, this repository, from 0.44.0 | [packages/ios](packages/ios/README.md) |
| Android (Kotlin) | `ft-engage-sdk` | JitPack, `com.github.devfunmilayor:ft-engage-sdk:v0.44.0` | [packages/android](packages/android/README.md) |
| Unity (C#), not yet run in the Unity editor or on a device | `io.ftengage.sdk` | Unity Package Manager, this repository, `?path=packages/unity` | [packages/unity](packages/unity/README.md) |

Apps use a **public key** (`pk_test_...` in sandbox, `pk_live_...` in production). Every app SDK refuses to start with a secret key.

### Servers

| Language | Package | Install | Guide |
|---|---|---|---|
| Node.js | `@ft-engage/node` | `npm install @ft-engage/node` | [packages/server-node](packages/server-node/README.md) |
| Python | `ft-engage` | Not on PyPI yet: `pip install "git+https://github.com/devfunmilayor/ft-engage-sdk.git@v0.38.0#subdirectory=packages/server-python"` | [packages/server-python](packages/server-python/README.md) |
| Go | `ftengage` | `go get github.com/devfunmilayor/ft-engage-sdk/packages/server-go@v0.31.0` | [packages/server-go](packages/server-go/README.md) |
| PHP | `ft-engage/server` | Not on Packagist yet: add this repository as a `vcs` repository in `composer.json`, then `composer require ft-engage/server:^0.38.0` ([how](packages/server-php/README.md)) | [packages/server-php](packages/server-php/README.md) |

Servers use a **secret key** (`sk_...`) and keep it out of every app. Each library uses only its language's standard library, and every server library refuses a public key.

## What each app SDK does for you

| | Flutter | Web and React | React Native | iOS | Android |
|---|---|---|---|---|---|
| Screens | Named routes | Route changes | React Navigation | View controllers | Activities |
| Taps, rage taps and dead taps | Yes | Clicks, with their text | `engage.tap` | Yes | Yes |
| What is on screen, in words | Yes | Yes | `engage.content` | Every 1.5 s | Every 1.5 s |
| Errors people see | Yes | Alerts and dialogs | Alerts, and `engage.content` | Alerts and red text | Field errors and red text |
| Crashes, with the trail before them | Yes | Uncaught errors | Yes | On next launch | On next launch |
| Report issues (`reportIssue`), reached within a minute | Yes | Yes | Yes | Yes | Yes |
| Errors on sign in, payment and verification screens become issues | Yes | Yes | Yes | Yes | Yes |
| Sessions and lifecycle | Yes | Yes | Yes | Yes | Yes |
| Links, UTM tags and ad click ids | `trackLinkOpened` | Page that opened | Deep links | `FtEngageUIKit.opened` | Opening intent |
| Signed identity hash | Yes | Yes | Yes | Yes | Yes |
| Consent before collecting | Yes | Yes | Yes | Yes | Yes |
| Push token, permission and receipts | `ft_engage_firebase` | `setPush`, `handlePushClicks` | `trackPush` | `FtEngagePush` | `FtEngagePush` |
| In-app messages | Yes | Yes | Yes | Yes | Yes |
| Slots inside your screens ([guide](docs/in-app.md#slots)) | `EngageSlot` | `mountSlot`, `<EngageSlot />` | `<EngageSlot />` | `EngageSlot` | `EngageSlotView` |
| App Inbox | Yes, with `EngageInbox` | Yes, with `createInboxStore` | Yes, with `useInbox` | Yes | Yes |
| Push images and deep links | Yes | Yes | Yes | Yes, with `FtEngageNotifications` | Yes |
| Push buttons | iOS with `FtEngageNotifications`; Android when your app draws them | Yes | iOS with `FtEngageNotifications`; Android when your app draws them | Yes, with `FtEngageNotifications` | Yes, with `FtEngagePush.show` |
| Session replay of the real screen, masked on the device | Yes | Yes | Yes | Yes | Yes |
| Edge AI: screen kind, error meaning, names masked, struggle help on the device | `ai: true` | `ai: true` | `ai: true` | `config.ai = true` | `ai = true` |
| App integrity: root, jailbreak, emulator, debugger, hooking and repackaging, with a risk score | Root, jailbreak, emulator, hooks (`integrity: true`) | Automation and headless browsers | Native checks, App Attest, Play Integrity | Jailbreak, debugger, hooks, App Attest | Root, emulator, Frida and Xposed, signature, installer, Play Integrity |
| NDPA consent receipts (`recordConsent`) | Yes | Yes, with a consent banner | Yes | Yes | Yes |
| Chat with your team (own `ck_` key): replies, photos, voice notes, read ticks, offline | `EngageChatScreen` | `startChatWidget` | `useChat` | `EngageChatView` (`FtEngageChatUI`) | `EngageChatScreen` (`ft-engage-android-chat`) |
| Messenger: chats, calls, updates and help in one place (needs a server with the messenger endpoints) | `EngageMessenger` | `startMessenger` | `EngageMessenger` | `EngageMessenger` | `EngageMessenger` |
| Your own tasks (`taskStarted`, `taskFinished`, `taskFailed`) | Yes | Yes | Yes | Yes | Yes |

Masking happens on the device. Events and screen words never carry field values, emails, amounts or long numbers. Replay pictures show the screen as it was with passwords, PINs, codes, identity, card and account numbers, emails and phone numbers painted over ([what is covered](docs/replay.md#what-is-painted-over)). Mark anything private as sensitive to keep it out completely: `EngageSensitive` in Flutter, `data-engage-sensitive` on the web, and `view.engageSensitive = true` on iOS and Android.

## Integrate

The same three steps on every platform: start the SDK once with your public key and endpoint, identify the person after sign in, and track what matters.

The hosted sandbox API is at `https://engage-api-eeojamjqqa-ew.a.run.app`, and the examples below use it. Copy your project's key and endpoint from the console's Get started page. Production gets its own address when it opens.

### Flutter

```bash
flutter pub add ft_engage_flutter
```

```dart
import 'package:ft_engage_flutter/ft_engage_flutter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final engage = await FtEngage.init(
    publicKey: const String.fromEnvironment('ENGAGE_KEY'),
    endpoint: Uri.parse('https://engage-api-eeojamjqqa-ew.a.run.app'),
    appVersion: '1.0.0',
    insights: const InsightsConfig(),
  );
  runApp(MaterialApp(
    navigatorObservers: [engage.navigatorObserver],
    builder: (context, child) => EngageInsights(engage: engage, child: child!),
    home: const HomePage(),
  ));
}

await engage.identify('user_1001', email: 'ada@example.com', traits: {'plan': 'free'});
await engage.track('signup.completed', props: {'plan': 'free'});
```

Pass the key at build time with `flutter run --dart-define=ENGAGE_KEY=pk_test_...`. For push through Firebase add `ft_engage_firebase` (see [push](docs/push.md)). To try it without a server, run `dart run example/tool/mock_server.dart` and then the example app.

### Web and React

```bash
npm install @ft-engage/sdk
```

```ts
import { FtEngage, browserStorage } from '@ft-engage/sdk';
import { autoTrack } from '@ft-engage/sdk/web';

const engage = await FtEngage.init({
  publicKey: 'pk_test_...',
  endpoint: 'https://engage-api-eeojamjqqa-ew.a.run.app',
  platform: 'web',
  appVersion: '1.0.0',
  storage: browserStorage(),
});
autoTrack(engage);

await engage.identify('user_1001', { email: 'ada@example.com' });
engage.track('signup.completed', { plan: 'free' });
```

For React, Next.js and Vite, see [packages/js](packages/js/README.md#react).

### React Native

```bash
npm install @ft-engage/react-native @react-native-async-storage/async-storage
```

```tsx
import { initEngage, trackNavigation } from '@ft-engage/react-native';

const { engage } = await initEngage({ publicKey: 'pk_test_...', endpoint: 'https://engage-api-eeojamjqqa-ew.a.run.app', appVersion: '1.0.0' });

<NavigationContainer
  ref={navigationRef}
  onReady={() => trackNavigation(engage, navigationRef.getRootState())}
  onStateChange={() => trackNavigation(engage, navigationRef.getRootState())}
/>
```

### iOS

Add `https://github.com/devfunmilayor/ft-engage-sdk.git` in Xcode (File, Add Package Dependencies), from version 0.44.0.

```swift
import FtEngage

let engage = try FtEngage(config: EngageConfig(
  publicKey: "pk_test_...",
  endpoint: URL(string: "https://engage-api-eeojamjqqa-ew.a.run.app")!,
  appVersion: "1.0.0"
))
FtEngageUIKit.start(engage)

await engage.identify("user_1001", email: "ada@example.com")
engage.track("signup.completed", ["plan": "free"])
```

### Android

Add `maven("https://jitpack.io")` to your repositories in `settings.gradle.kts`, then the dependency:

```kotlin
implementation("com.github.devfunmilayor:ft-engage-sdk:v0.44.0")
```

```kotlin
class App : Application() {
    lateinit var engage: FtEngage
    override fun onCreate() {
        super.onCreate()
        engage = FtEngageAndroid.start(this, EngageConfig(
            publicKey = "pk_test_...",
            endpoint = "https://engage-api-eeojamjqqa-ew.a.run.app",
            appVersion = BuildConfig.VERSION_NAME,
        ))
    }
}

engage.identify("user_1001", email = "ada@example.com")
engage.track("signup.completed", mapOf("plan" to "free"))
```

### Your server

```js
import { FtEngageServer, eventIdFrom, signIdentity } from '@ft-engage/node';

const engage = new FtEngageServer({ secretKey: process.env.ENGAGE_SECRET_KEY, endpoint: 'https://engage-api-eeojamjqqa-ew.a.run.app' });
await engage.track([{ eventId: eventIdFrom(`order:${order.id}:shipped`), name: 'order.shipped', installId, userId: 'user_1001' }]);
res.json(signIdentity(process.env.ENGAGE_IDENTITY_SECRET, user.id, 24 * 3600));
```

The same calls exist in [Python](packages/server-python/README.md), [Go](packages/server-go/README.md) and [PHP](packages/server-php/README.md).

## What was bought

On the event that carries `revenue`, add a `sku` property with the product's code from your catalogue, one event for each product. FT.Engage then shows what sells and what is bought together. See [the `sku` convention](docs/event-naming.md#what-was-bought-sku).

## Docs

| Guide | What it covers |
|---|---|
| [Getting started](docs/getting-started.md) | Keys, environments, consent and checking it works, on every platform |
| [API reference](docs/api.md) | Every public call, per platform, and the shared rules for identity and delivery |
| [Behaviour insights](docs/insights.md) | Screens, taps, screen content and errors, per platform |
| [Push notifications](docs/push.md) | Push tokens and permission |
| [Issues](docs/issues.md) | Failed sign ins, payments and verifications, reported and answered within a minute |
| [In-app messages](docs/in-app.md) | Cards and banners built in the console |
| [App Inbox](docs/inbox.md) | Messages that stay in the app until read |
| [Session replay](docs/replay.md) | The real screen, masked on the device, on every platform |
| [Event naming](docs/event-naming.md) | Names and properties the platform accepts |
| [Limiting a key](docs/keys.md) | Allowed origins, allowed apps and quotas |
| [Privacy and data collected](docs/privacy.md) | Exactly what each SDK sends |
| [Protocol](docs/PROTOCOL.md) | The wire format every SDK follows |
| [Versioning](docs/versioning.md) | How releases and tags work |

The product documentation is at [ft-engage-docs-5042.web.app](https://ft-engage-docs-5042.web.app/docs/). The HTTP API is described in the [API reference](https://ft-engage-docs-5042.web.app/docs/api/), with [every route](https://ft-engage-docs-5042.web.app/docs/api-routes/) and an [OpenAPI file](https://ft-engage-docs-5042.web.app/openapi.json).

## Repository layout

| Path | What it is |
|---|---|
| `packages/contracts` | JSON Schemas for the wire format, and shared test vectors |
| `packages/core`, `packages/flutter`, `packages/firebase` | The Dart client, the Flutter plugin and the Firebase push source |
| `packages/js`, `packages/react-native` | The web SDK and its React Native binding |
| `packages/ios`, `packages/android` | The Swift package and the Kotlin library |
| `packages/unity` | The Unity package |
| `packages/server-node`, `server-python`, `server-go`, `server-php` | Server libraries |
| `example` | A Flutter app that runs against a mock server in this repository |
| `docs` | The guides above |

## Develop

See [CONTRIBUTING.md](CONTRIBUTING.md) for how to build and test every package. Licensed under Apache-2.0.
