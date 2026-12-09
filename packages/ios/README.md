# FtEngage for iOS

FT.Engage for native iOS apps (Swift Package Manager, iOS 14+). It follows the shared [SDK protocol](../../docs/PROTOCOL.md).

Add the package in Xcode (File > Add Package Dependencies) or in `Package.swift`:

```swift
.package(url: "https://github.com/devfunmilayor/ft-engage-sdk.git", from: "0.25.0")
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

## Where installs came from

`FtEngageUIKit.start` asks AdServices for the Apple Search Ads token once, on the first launch, and reports it after the install is registered. The token needs no permission prompt and no tracking consent from Apple; FT.Engage exchanges it with Apple and only learns whether the install came from a Search Ads campaign. Apple can take a moment to know about a new install, so the token is sent up to 3 times, 30 seconds apart.

In a SwiftUI app without `FtEngageUIKit.start`, call `await engage.reportAppleSearchAds()` once after `FtEngage` is created.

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

## Report issues

```swift
try await engage.reportIssue(.signInFailed, code: "wrong_credentials", httpStatus: 401, requestId: requestId, attemptedEmail: emailField.text)
```

Records a problem the person just hit with the current screen, and when they are known in your project reaches them within a minute. Never pass a password. Errors shown on sign in, payment and verification screens become issues on their own. See [issues](../../docs/issues.md).
