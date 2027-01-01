# FT.Engage for Unity

Identify people, record events and revenue, register for push, decide which in-app message to show, attribute installs and links, respect consent and keep everything in a queue while the game is offline. It speaks the same [protocol](../../docs/PROTOCOL.md) as the other SDKs.

**Status:** nothing in this package has been run inside Unity, in the editor or on a device. That includes push registration, in-app messages and attribution. The client in `Runtime/Core` is plain C# and is tested with .NET against a stand-in server. The two files in `Runtime/Unity` have not been compiled against Unity. Try it in a test build before you ship it.

## Install

Unity 2021.3 or later. In the Package Manager choose **Add package from git URL** and give the address of this repository followed by `?path=packages/unity#unity-v0.3.0`, which pins this release.

## Use

```csharp
using FtEngage;

var engage = FtEngageUnity.Init(new EngageConfig
{
    PublicKey = "pk_test_...",
    Endpoint = "https://your-api-address",
    RequireConsent = true,
});

engage.SetConsent(true);
engage.Identify("user-42", traits: new Dictionary<string, object> { { "level", 3 } });
engage.Track("level.completed", new Dictionary<string, object> { { "level", 3 } });
engage.Track("purchase.completed", revenue: new Revenue(150000, "NGN"));
engage.RecordConsent(new Dictionary<string, bool> { { "marketing_email", false } });
```

Call it from the main thread. Use a public key only; a secret key is refused. In the editor or a desktop build set `Platform` to `ios`, `android` or `web`.

- **Revenue** is a whole number of the smallest unit with a currency, never a property. Money and secret looking property names and card numbers are refused.
- **Offline** events are saved under `Application.persistentDataPath`, at most 1000, oldest dropped, and sent in batches of 50. A batch the server rejects (400 or 422) is dropped; anything else is tried again with a growing wait.
- **Consent** `RequireConsent` sends nothing until `SetConsent(true)`. `SetConsent(false)` throws away what is waiting. `Forget()` starts again as a new install.
- **Signed identity** pass `userHash` and `userHashExpiresAt` made by your server. `OnIdentityRefused` tells you when to ask for a new one.
- **Sealed calls** are on by default. Set `Encrypt = false` to turn them off. A success that is not sealed is refused. `RequireSealed = true` never falls back to plain calls, and `PinnedServerKeys` accepts only the server keys you list; see [sealed calls](../../docs/PROTOCOL.md#sealed-calls) for what this does and does not protect. Unity has no built in P-256 or AES-GCM, so both are written in C# here and checked against .NET and the shared test vector. The P-256 multiplication and the GCM hash are written to take the same steps whatever the key; this has not been measured on a device or reviewed by an outside cryptographer. The AES block cipher is Unity's own managed one, which is not hardened against another program on the same device watching the cache, and keys are not wiped from memory. Sealing sits on top of TLS and does not replace it.

## Push

Unity has no push of its own. Ask for permission and get the token with your push plugin (Firebase Cloud Messaging, for example), then pass both on, at start and whenever the token changes:

```csharp
engage.SetPush("granted", token);   // or "denied", "unknown"
```

The state is kept on the device and sent with every registration, including after `Forget()`. Notifications are not displayed, and `push.received` and `push.opened` are not reported by this package.

## In-app messages

The SDK fetches the live messages, keeps them for offline use and applies the trigger, screen, delay, limit and priority rules of the other SDKs. **It draws nothing.** Draw the message with your own UI and say what happened:

```csharp
engage.OnInApp = message =>
{
    myPopup.Show(message.Title, message.Body, message.ButtonLabel,
        onButton: () => { engage.InAppClicked(message); Follow(message.ActionUrl); },
        onClose: () => engage.InAppDismissed(message));
    engage.InAppShown(message);
};
```

One message is offered at a time, so always call `InAppClicked` or `InAppDismissed`. Set `OnInApp` straight after `Init`: a message that comes due with no handler is dropped. The server sends this package the plain card (title, text, one button, optional picture), not version 2 designs, and `ActionUrl` is yours to check and follow. `InAppMessages = false` turns it off.

## Support chat

The package draws no chat screen. `EngageChat` talks to the team and you draw the messages.

```csharp
var chat = engage.Chat("ck_test_...", name: "Ada");
chat.Changed += () => myChatView.Show(chat.Messages, chat.Typing);

await chat.RefreshAsync();          // when your chat screen appears
await chat.SendAsync("My coins are missing");
_ = chat.ListenAsync();             // live replies, once there is a conversation
await chat.MarkReadAsync();
```

`TalkToPersonAsync`, `EndAsync`, `RateAsync` and `StartNewChat` do what they say. `FeaturesAsync` says what the project has switched on, and `ReactAsync`, `SetMutedAsync`, `EmailCopyAsync`, `TicketsAsync`, `HelpAsync` and the `topicId` of `SendAsync` use those parts. A message written offline is kept in memory until the game closes and goes with the next call. `ListenAsync` returns when the connection closes, so call it again while the screen is open, and `StopListening` when it closes. Set `LiveEndpoint` in the config when your live address differs from the API address. WebGL has no .NET socket, so pass your own `IEngageSocketFactory` there. None of this has been run inside Unity or against a real server.

## Attribution and links

```csharp
engage.OnDeepLink = link => OpenScreen(link.Route, link.Params);

// Links that open the game.
Application.deepLinkActivated += engage.OpenLink;
if (!string.IsNullOrEmpty(Application.absoluteURL)) engage.OpenLink(Application.absoluteURL);

// Once per install. Unity cannot read these itself: get them from a native plugin.
if (engage.NeedsInstallSource) engage.ReportInstallSource(referrer: playInstallReferrer, appleToken: adServicesToken);
```

`OpenLink` records campaign tags and ad click ids, and sends an https address to the server, so pass it only links meant to be opened this way. With neither a referrer nor a token, an iPhone build can ask for a probable match with `ReportInstallSource(probable: true, osVersion: "17.2")`. `engage.Attribution` says where the install came from once the server has matched it. Nothing is recorded while consent is missing.

`FtEngageUnity` calls `Tick()` each frame, which is what runs `OnInApp` and `OnDeepLink`. If you use `EngageClient` on its own, call it yourself.

## Not included

Screen replay, chat screens, chat files and voice notes, support calls, the inbox, showing notifications, push receipts and version 2 in-app designs. On WebGL the files are kept in the browser's storage, which the browser may write late, and the server must allow the page's origin.

## Test

With the .NET 8 SDK, no Unity needed:

```bash
sh Tests~/run.sh
```

## What was bought

Add a `sku` property to the event that carries the revenue, with the same code the product has in your catalogue. FT.Engage then shows which products sell, which are bought together and how demand is moving. See [the `sku` convention](../../docs/event-naming.md#what-was-bought-sku).

```csharp
engage.Track("purchase.completed", new Dictionary<string, object> { { "sku", "data-5gb" } }, revenue: new Revenue(250000, "NGN"));
```
