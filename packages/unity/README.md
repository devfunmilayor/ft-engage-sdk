# FT.Engage for Unity

Identify people, record events and revenue, respect consent and keep everything in a queue while the game is offline. It speaks the same [protocol](../../docs/PROTOCOL.md) as the other SDKs.

**Status:** this package has not yet been run in the Unity editor or on a device. The client in `Runtime/Core` is plain C# and is tested with .NET. The two files in `Runtime/Unity` have not been compiled against Unity. Try it in a test build before you ship it.

## Install

Unity 2021.3 or later. In the Package Manager choose **Add package from git URL** and give the address of this repository followed by `?path=packages/unity`.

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

Not included: push delivery, in-app messages, screen replay, chat and attribution. Get the push token with your own plugin and pass it to `SetPush`. On WebGL the files are kept in the browser's storage, which the browser may write late, and the server must allow the page's origin.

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
