# FtEngage for iOS

FT.Engage for native iOS apps (Swift Package Manager, iOS 14+). It follows the shared [SDK protocol](../../docs/PROTOCOL.md).

Add the package in Xcode (File > Add Package Dependencies) or in `Package.swift`:

```swift
.package(url: "https://github.com/devfunmilayor/ft-engage-sdk.git", from: "0.45.1")
```

Then:

```swift
import FtEngage

let engage = try FtEngage(config: EngageConfig(publicKey: "pk_test_...", endpoint: URL(string: "https://engage-api-eeojamjqqa-ew.a.run.app")!, appVersion: "1.0.0"))
FtEngageUIKit.start(engage)

await engage.identify("user_1001", email: "ada@example.com")
await engage.track("transfer.sent", ["method": "bank"])
```

`FtEngageUIKit.start` records each view controller as a screen, reads what is on screen every 1.5 seconds (the title, labels, buttons, text fields and whether they are filled, images, list cells, alerts and red error text, never field values), records taps and taps that hit nothing, saves crashes and sends them on the next launch with the trail of what the person did (your existing exception handler still runs), and flushes when the app goes to the background. Call `FtEngageUIKit.opened(url)` with the link that opened the app to record UTM tags and Meta, TikTok, Snapchat, Google, X and LinkedIn click ids.

Set `view.engageSensitive = true` on any view to keep it out of screen reading. Text is masked on the device: emails, amounts of money and runs of four or more digits. SwiftUI apps call `engage.screen("Name")` in `.onAppear` and `engage.content(...)` where useful.

## What was bought

Pass `revenue` when an event earned money, with a `sku` property that matches the product's code in your catalogue. The amount is in the smallest unit of the currency, so 250000 kobo is ₦2,500, and the currency is its three letter ISO code. An amount or code outside those rules is refused when you make the `Revenue`.

```swift
await engage.track("purchase.completed", ["sku": "data-5gb"], revenue: try Revenue(250000, "NGN"))
```

See [the `sku` convention](../../docs/event-naming.md#what-was-bought-sku).

## Where installs came from

`FtEngageUIKit.start` asks AdServices for the Apple Search Ads token once, on the first launch, and reports it after the install is registered. The token needs no permission prompt and no tracking consent from Apple; FT.Engage exchanges it with Apple and only learns whether the install came from a Search Ads campaign. Apple can take a moment to know about a new install, so the token is sent up to 3 times, 30 seconds apart.

In a SwiftUI app without `FtEngageUIKit.start`, call `await engage.reportAppleSearchAds()` once after `FtEngage` is created.

## Links that open the right screen (0.28)

Give each link a destination in the console and register your link domain as an associated domain (`applinks:go.example.com`). When the app is opened from a link, pass it to FT.Engage and open the screen it names:

```swift
engage.onDeepLink { link in
    router.open(link.route ?? "/", params: link.params)   // runs on the main actor
}

// SwiftUI
.onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { engage.handleUserActivity($0) }
// UIKit: in application(_:continue:restorationHandler:)
engage.handleUserActivity(userActivity)
```

`link` is an `EngageDeepLink` with `route`, `params`, `url`, `source`, `campaign`, `link`, `deferred`, `method` and `confidence`. `handleLink(url)` takes a URL you got another way. Only `https` links are used. A link is reported once, kept for up to 24 hours when the network is down, and delivered to the handler once. One that arrives before the handler is registered is kept for it.

If someone taps a link before installing, the first launch asks the server whether a recent click from the same network and OS version matches (`deferred` is true and `confidence` is `"probable"`). Set `config.probableMatching = false` to turn that off.

## Chat

`FtEngageChat` (in `FtEngage`) is the chat engine; the `FtEngageChatUI` product adds the SwiftUI screen (iOS 16 and later).

```swift
let chat = await FtEngageChat.start(chatKey: "ck_live_…", endpoint: URL(string: "https://api.example.com")!)
EngageChatView(chat: chat)
```

Add `NSMicrophoneUsageDescription` for voice notes.

**Colours, reps and notifications (0.26).** `EngageChatView` uses the console's palette in light and dark, shows the rep's photo and name in a chat with a person, an "AI assistant" badge while the AI answers, and a "Chat notifications" switch in its menu. To open the chat when someone taps a reply notification, set the opener once and keep calling `FtEngagePush.opened` from `userNotificationCenter(_:didReceive:)`:

```swift
FtEngagePush.onChatOpened = { _ in router.present(EngageChatView(chat: chat)) }
```

**Foul language and calls (0.35).** When a message uses foul language the reply carries a warning: `EngageChatView` shows it above the message box, and your own screen reads `chat.snapshot.conduct` (`level` is `warning` or `strict`) and calls `chat.dismissConduct()` once it was seen. A call to the team uses `engage.placeSupportCall()`; `merged` is true when the team was already ringing, so answer with `answerSupportCall`. `SupportCall.call(engage)` from `FtEngageCalls` does this for you. The live chat reconnects by itself after a dropped connection.

**Messenger (0.43).** `EngageMessenger.open(chat)`, or `EngageMessengerView` in your own navigation, shows chats, calls, updates and help in one place. It needs a server with the messenger endpoints.

## In-app messages

Messages built in the console are drawn over your app. Attach once, after `FtEngageUIKit.start`:

```swift
FtEngageInApp.attach(
    engage,
    style: InAppStyle(accent: .systemGreen),
    onAction: { action in
        switch action {
        case .openScreen(let route, let params):   // "/transfer/:id" with ["id": "123"]
            router.go(route, params)
            return true
        case .openChat:
            presentSupportChat()
            return true
        default:
            return false                              // the SDK opens links and asks for push itself
        }
    },
    onCustom: { payload in drawMySurvey(payload) }   // layout "custom"; call FtEngageInApp.customClicked() or customDismissed()
)
```

SwiftUI: `.engageInApp(engage, style:, onAction:, onCustom:)`. The older `open:` parameter still works for links your `onAction` did not handle.

A message can be a card, a banner, a bottom sheet, full screen, a swipeable carousel, a picture with tappable areas, or your own. It can hold headings, text, pictures, up to three buttons with several actions each, a rating, a countdown and a code to copy. It sets its own colours, corner radius and animation on top of your `InAppStyle`, follows Dark Mode, Dynamic Type, VoiceOver and Reduce Motion, and keeps its pictures on the device.

### Messages that match your app (unreleased)

A message set to match your app in the console takes the window's `tintColor`, the system background and label colours, light or dark, Dynamic Type (up to 200%), right to left, reduced motion and increased contrast, fits phones, tablets and landscape, and corrects weak contrast. It is worked out on the device, and again when the theme, text size or window changes while the message is open. Say only what cannot be read:

```swift
FtEngageInApp.attach(engage, design: EngageDesign(radius: 12, font: "Inter"))
// SwiftUI: .engageInApp(engage, design: EngageDesign(primary: UIColor(named: "Brand")))
```

`EngageDesign` takes `primary`, `onPrimary`, `surface`, `onSurface`, `muted`, `outline` (also per mode in `light:` and `dark:`), `radius`, `buttonRadius`, `buttonHeight`, `font`, `headingFont`, `baseSize` and `space`. A colour set on the campaign wins, then `design`, then what you changed in `InAppStyle`, then the app's own. SwiftUI's `.tint` is not the window's tint: pass it as `primary`. Messages saved without this setting are drawn as before.

So the console can preview messages in your app's look, the SDK sends those colours, font names, sizes and corner shapes when they change, at most once a day. It never sends text size, contrast or other settings of the person, the window size or anything on screen, and reads nothing while increased contrast is on. Turn it off with `config.shareDesign = false`; messages still match your app.

### Slots (unreleased)

A slot is a place in your own screen that the console fills with a banner or a carousel.

```swift
EngageSlot(engage, id: "home_top")                               // SwiftUI
stack.addArrangedSubview(EngageSlotView(engage, id: "home_top")) // UIKit, with Auto Layout
```

An empty slot takes no space, and a message fetched earlier is drawn at once, also offline. Pass `screen:` to name the screen in the console, and `onAction:` to open your screens from its buttons. Going somewhere from a slot keeps the message there; closing it hides it for good. `inapp.shown` is sent once per session, when half of it is inside the window.

`onAction` is offered `openScreen`, `openUrl`, `deepLink`, `openChat` and `pushPermission`. Return `true` when you handled one. Without a handler, `openUrl` and `deepLink` open with the system (never `javascript:`, `data:` or `file:`), and `pushPermission` asks for notification permission. `close`, `page`, `copy` and `track` are always handled by the SDK. Tapping a button counts one click however many actions it runs.

Tell the console which screens your app can open, so every button, push and link can pick one from a list. Call it on every launch; it sends once and only when the list changed:

```swift
await engage.registerScreens([
    EngageScreen(route: "/cards", name: "Cards"),
    EngageScreen(route: "/transfer/:id", name: "Transfer"),   // :id is a parameter
])
```

From 0.27 the SDK also reports `app.opened` when a session starts, which is what the console's "App opened" trigger listens for.

## Report issues

```swift
try await engage.reportIssue(.signInFailed, code: "wrong_credentials", httpStatus: 401, requestId: requestId, attemptedEmail: emailField.text)
```

Records a problem the person just hit with the current screen, and when they are known in your project reaches them within a minute. Never pass a password. Errors shown on sign in, payment and verification screens become issues on their own. See [issues](../../docs/issues.md).

## Device secret

The SDK makes a secret, keeps it with the install id and sends it with its requests, so a key and an install id are not enough to read this device's chat or inbox. `FtEngageChat.start` finds it in the same storage as the SDK. If you pass `installId` with a different storage, pass `deviceSecret` from `FtEngage` as well.
