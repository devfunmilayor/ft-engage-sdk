# FtEngage for Android

FT.Engage for native Android apps (Kotlin, minSdk 23). It follows the shared [SDK protocol](../../docs/PROTOCOL.md).

It is built by JitPack from the tags in this repository. Add JitPack to your repositories in `settings.gradle.kts`, then the dependency:

```kotlin
dependencyResolutionManagement {
    repositories {
        google()
        mavenCentral()
        maven("https://jitpack.io")
    }
}
```

```kotlin
dependencies {
    implementation("com.github.devfunmilayor:ft-engage-sdk:v0.44.0")
}
```

```kotlin
class App : Application() {
    lateinit var engage: FtEngage
    override fun onCreate() {
        super.onCreate()
        engage = FtEngageAndroid.start(this, EngageConfig(publicKey = "pk_test_...", endpoint = "https://engage-api-eeojamjqqa-ew.a.run.app", appVersion = BuildConfig.VERSION_NAME))
    }
}

engage.identify("user_1001", email = "ada@example.com")
engage.track("transfer.sent", mapOf("method" to "bank"))
```

`FtEngageAndroid.start` records each activity as a screen, reads what is on screen every 1.5 seconds (the title, text, buttons, text fields and whether they are filled, field errors, images, list items and red error text, never field values), records taps and taps that hit nothing, saves crashes and sends them on the next launch with the trail of what the person did (your existing crash handler still runs), reads the deep link that opened an activity for UTM tags and Meta, TikTok, Snapchat, Google, X and LinkedIn click ids, and flushes when the app goes to the background. Report Compose screens with `engage.screen("Name")` and `engage.content(...)`.

Set `view.engageSensitive = true` on any view to keep it out of screen reading. Text is masked on the device: emails, amounts of money and runs of four or more digits.

Build and test: `./gradlew :ftengage:testDebugUnitTest`.

## What was bought

Pass `revenue` when an event earned money, with a `sku` property that matches the product's code in your catalogue. The amount is in the smallest unit of the currency, so 250000 kobo is ₦2,500, and the currency is its three letter ISO code. An amount or code outside those rules is refused when you make the `Revenue`.

```kotlin
engage.track("purchase.completed", mapOf("sku" to "data-5gb"), Revenue(250000, "NGN"))
```

See [the `sku` convention](../../docs/event-naming.md#what-was-bought-sku).

## Where installs came from

Add Google's install referrer library and the SDK reads the Play Store referrer once, on the first launch, and reports it after the install is registered. Installs from FT.Engage tracking links are then attributed exactly.

```kotlin
dependencies {
    implementation("com.android.installreferrer:installreferrer:2.2")
}
```

Without the library nothing is read, and links the app is opened with are still reported. `engage.reportInstallSource(referrer)` reports a referrer you read yourself.

## Links that open the right screen (0.28)

Give each link a destination in the console, and add your link domain to the manifest so Android opens it in your app:

```xml
<activity android:name=".MainActivity" android:launchMode="singleTop">
  <intent-filter android:autoVerify="true">
    <action android:name="android.intent.action.VIEW" />
    <category android:name="android.intent.category.DEFAULT" />
    <category android:name="android.intent.category.BROWSABLE" />
    <data android:scheme="https" android:host="go.example.com" />
  </intent-filter>
</activity>
```

```kotlin
engage.onDeepLink { link -> navigate(link.route ?: "/", link.params) }   // runs on the main thread

override fun onCreate(savedInstanceState: Bundle?) { super.onCreate(savedInstanceState); engage.handleIntent(intent) }
override fun onNewIntent(intent: Intent) { super.onNewIntent(intent); engage.handleIntent(intent) }
```

`link` is an `EngageDeepLink` with `route`, `params`, `url`, `source`, `campaign`, `link`, `deferred`, `method` and `confidence`. `handleLink(url)` takes an address you got another way. Only `https` links are used. A link is reported once, kept for up to 24 hours when the network is down, and delivered to the handler once. One that arrives before the handler is registered is kept for it.

When the install referrer carries a link (someone tapped it before installing), the first launch delivers it with `deferred` set to true.

## Chat

`implementation("com.github.devfunmilayor.ft-engage-sdk:ft-engage-android-chat:<version>")` adds the chat engine and its Jetpack Compose screen.

```kotlin
val chat = FtEngageChat.start(context, "ck_live_…", "https://api.example.com")
setContent { EngageChatScreen(chat, onBack = ::finish) }
```

**Colours, reps and notifications (0.26).** `EngageChatScreen` uses the console's palette in light and dark, shows the rep's photo and name in a chat with a person, an "AI assistant" badge while the AI answers, and a "Chat notifications" switch in its menu. To open the chat when someone taps a reply notification, set the opener in `Application.onCreate` and keep calling `FtEngagePush.openedFrom(engage, intent)` from your activity:

```kotlin
FtEngagePush.onChatOpened = { _ -> startActivity(Intent(this, ChatActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
```

**Foul language and calls (0.35).** When a message uses foul language the reply carries a warning: `EngageChatScreen` shows it above the message box, and your own screen reads `chat.snapshot.value.conduct` (`level` is `warning` or `strict`) and calls `chat.dismissConduct()` once it was seen. A call to the team uses `engage.placeSupportCall()`; `merged` is true when the team was already ringing, so answer with `answerSupportCall`. `SupportCall.call(context, engage)` from `ft-engage-android-calls` does this for you. The live chat reconnects by itself after a dropped connection.

**Messenger (0.43).** `EngageMessenger.open(context, chat)` shows chats, calls, updates and help in one place. It needs a server with the messenger endpoints.

## Report issues

```kotlin
engage.reportIssue(IssueKind.SIGN_IN_FAILED, code = "wrong_credentials", httpStatus = 401, requestId = requestId, attemptedEmail = emailField.text.toString())
```

Records a problem the person just hit with the current screen, and when they are known in your project reaches them within a minute. Never pass a password. Errors shown on sign in, payment and verification screens become issues on their own. See [issues](../../docs/issues.md).

## In-app messages (0.27)

Messages built in the console (cards, banners, sheets, full screen, carousels, tappable pictures, ratings, countdowns, promo codes and your own custom ones) are drawn over your activities. Call `attach` once, in `Application.onCreate`, after `FtEngageAndroid.start`:

```kotlin
FtEngageInApp.attach(
    engage, this,
    onAction = { action ->
        when (action) {
            is EngageAction.OpenScreen -> { router.open(action.route, action.params); true } // /transfer/:id + params
            EngageAction.OpenChat -> { startActivity(Intent(this, ChatActivity::class.java)); true }
            else -> false // links, close, copy, page, track and the notification prompt are done by the SDK
        }
    },
    onCustom = { payload -> showMySurvey(payload) }, // layout "custom": draw it yourself
)
```

- `onAction` hears every button, picture area and link as an `EngageAction` (`OpenScreen`, `OpenUrl`, `DeepLink`, `Close`, `PushPermission`, `OpenChat`, `Track`, `Copy`, `Page`). Return `true` when you handled it. Without a handler, links open in the browser or the app that owns them (never `javascript:` or `data:` addresses), and screens and chat are left to you. Messages from older servers (a single button with a link) reach `onAction` as `DeepLink` too.
- For a custom message, `payload` is what the console sent plus `messageId`. Call `FtEngageInApp.customClicked(id)` or `customDismissed(id)` so it is counted.
- `style` and `darkStyle` set the default colours; a message's own style from the console is laid over them. Dark mode follows the phone.

Tell the console which screens your app can open, so it offers them when someone picks where a button goes:

```kotlin
engage.registerScreens(listOf(EngageScreen("/cards", "Cards"), EngageScreen("/transfer/:id", "Transfer")))
```

From 0.27 every session also reports `app.opened`, so messages that start on "App opened" show on Android.

### Messages that match your app (unreleased)

A message set to match your app in the console takes your activity theme's surface, text and primary colours (Material or AppCompat attributes, else the platform's), its font, light or dark, the text size (up to 200%), right to left (with `android:supportsRtl`), reduced motion and high contrast text, fits phones, tablets and landscape, and corrects weak contrast. It is worked out on the device. A Compose theme cannot be read, so say it once, along with anything else the XML theme does not carry:

```kotlin
FtEngageInApp.attach(engage, this, design = EngageDesign(primary = getColor(R.color.brand), radius = 12f, font = "inter"))
```

`EngageDesign` takes `primary`, `onPrimary`, `surface`, `onSurface`, `muted`, `outline` (also per mode in `light` and `dark`), `radius`, `buttonRadius`, `buttonHeight`, `font`, `headingFont`, `baseSize` and `space`. A colour set on the campaign wins, then `design`, then what you changed in `InAppStyle`, then the theme. Messages saved without this setting are drawn as before.

So the console can preview messages in your app's look, the SDK sends those colours, font names, sizes and corner shapes when they change, at most once a day. It never sends text size, contrast or other settings of the person, the window size or anything on screen, and reads nothing while high contrast is on. Turn it off with `EngageConfig(shareDesign = false)`; messages still match your app.

### Slots (unreleased)

A slot is a place in your own screen that the console fills with a banner or a carousel. Give it the full width and let it choose its height:

```kotlin
column.addView(EngageSlotView(this, engage, "home_top"))                  // Views
AndroidView({ EngageSlotView(it, engage, "home_top") }, Modifier.fillMaxWidth()) // Compose
```

The context must be an activity's. An empty slot takes no space, and a message fetched earlier is drawn at once, also offline. Pass `screen` to name the screen in the console, `design` as above, and `onAction` to open your screens from its buttons. Going somewhere from a slot keeps the message there; closing it hides it for good. `inapp.shown` is sent once per session, when half of it can be seen.

## Device secret

The SDK makes a secret, keeps it with the install id and sends it with its requests, so a key and an install id are not enough to read this device's chat or inbox. `FtEngageChat.start` finds it in the same storage as the SDK. If you pass `installId` with a different storage, pass `deviceSecret` from `FtEngage` as well.
