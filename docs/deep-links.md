# Deep links and attribution

A link made in the FT.Engage console (under Links) sends a person to the right place whether they have your app or not:

- **App installed:** the link opens your app, on the screen you chose.
- **App not installed:** the link sends them to the store. After they install and open the app for the first time, the SDK tells your app where they were going (a *deferred* deep link), so they land on the right screen instead of the home screen.

Either way, FT.Engage remembers where the person came from (source, medium, campaign and link) and you can use it in segments, journeys and reports.

**Needs SDK 0.28.0 or later.** Registering your screens (see [in-app messages](in-app.md)) lets the console offer them as destinations.

## What your app receives

One object, on every platform:

| Field | Meaning |
|---|---|
| `route` | The screen to open, such as `/cards/:id` with its parameters filled in. Empty when the link goes to a web page. |
| `params` | The screen's parameters, such as `{id: 'gold'}`. |
| `url` | A web address, when the link goes to a page or has no screen. |
| `source`, `campaign`, `link` | Where the person came from. |
| `deferred` | `true` when the person installed the app after clicking. |
| `method` | How the click was matched: `referrer`, `click_id`, `utm`, `apple_ads` or `probable`. |
| `confidence` | `exact`, or `probable` for an iPhone match made by network and OS version. |

Each link is delivered once. A link that arrives before your handler is ready is kept and delivered when you register it.

## Set up

### Flutter

```dart
engage.onDeepLink((link) {
  if (link.route != null) router.go(link.route!, extra: link.params);
});

// A link the app was opened with, from app_links or your router:
appLinks.uriLinkStream.listen(engage.handleLink);
```

### Web and React

```ts
engage.onDeepLink((link) => link.route && router.push(link.route));
engage.handleLink(window.location.href);
```

Pass `linkDomains: ['go.example.com']` to `FtEngage.init` and the page calls `handleLink` for you when its address is on one of them.

### React Native

```tsx
useDeepLink((link) => link.route && navigation.navigate(link.route, link.params));
```

Pass `autoLinks: true` to hand every `Linking` URL to FT.Engage for you.

### iOS

```swift
engage.onDeepLink { link in router.open(link.route ?? "/", params: link.params) }

// In your scene or app delegate
.onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { engage.handleUserActivity($0) }
```

Add your link domain under Associated Domains (`applinks:go.example.com`).

### Android

```kotlin
engage.onDeepLink { link -> navigate(link.route ?: "/", link.params) }

// In your activity's onCreate and onNewIntent
engage.handleIntent(intent)
```

Add an intent filter for your link domain with `android:autoVerify="true"`.

### Unity

Set `engage.OnDeepLink` and pass opened addresses to `engage.OpenLink`, as shown in [the package README](../packages/unity/README.md). The Unity package has not been run inside Unity.

## What FT.Engage needs from you

In the console, under Links:

- **iPhone:** your Apple team id and bundle id, so FT.Engage can host the `apple-app-site-association` file.
- **Android:** your package name and the SHA-256 fingerprint of your signing certificate, for `assetlinks.json`.
- **A link domain.** Ask whoever runs FT.Engage which domain to use, or add your own (a CNAME record, then verify).

## How a click is matched to an install

1. **Android:** the Play install referrer carries the click id. This is exact.
2. **Ad networks:** click ids from Meta, TikTok, Snapchat and Google, and Apple Search Ads tokens. Exact.
3. **iPhone, no other signal:** on the first open, the SDK asks for a *probable* match: the latest unclaimed click from the same network with the same OS version in the last 30 minutes. It is marked `probable`, is used once, and never replaces an exact match.

Probable matching can be turned off per project in the console, or in the app with `probableMatching: false`. Only hashed network and device-type fingerprints are kept, for 30 days. See [privacy](privacy.md).

## Opens from existing users

When someone who already has your app opens a link, FT.Engage records it as a *re-engagement*, not an install. Reports and journeys can tell the two apart.

## Reported

| Call | When |
|---|---|
| `POST /v1/attribution/install` | First open: sends the Play referrer, the Apple token, or the probable-match request. |
| `POST /v1/attribution/open` | `handleLink` was given an `https` link. Other addresses are ignored. |

If the person is offline, one link is kept and retried at the next start, then dropped after 24 hours.
