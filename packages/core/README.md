# ft_engage_core

Pure Dart core of the FT.Engage SDK. It has no Flutter dependency, so it also runs in plain Dart programs and tests.

```dart
final client = await EngageClient.create(
  config: EngageConfig(
    publicKey: 'pk_live_...',
    endpoint: Uri.parse('https://engage-api-eeojamjqqa-ew.a.run.app'),
  ),
  transport: HttpTransport(),
  storage: myEngageStorage,
);
await client.identify('user_1001');
await client.track('signup.completed', props: {'plan': 'free'});
await client.flush();
```

Most apps should use `ft_engage_flutter`, which supplies storage, lifecycle events and device registration. See the repository docs for the API reference and privacy notes.

## Other platforms

FT.Engage also has SDKs for the web and React (`@ft-engage/sdk`), React Native (`@ft-engage/react-native`), native iOS (Swift) and native Android (Kotlin), and server libraries for Node.js, Python, Go and PHP, all on one protocol. See the [repository README](https://github.com/devfunmilayor/ft-engage-sdk#pick-your-platform).

## What was bought

Add a `sku` property to the event that carries the revenue, with the same code the product has in your catalogue. FT.Engage then shows which products sell, which are bought together and how demand is moving. See [the `sku` convention](../../docs/event-naming.md#what-was-bought-sku).

```dart
await engage.track('purchase.completed', props: {'sku': 'data-5gb'}, revenue: const Revenue(250000, 'NGN'));
```
