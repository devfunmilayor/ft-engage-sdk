# Event naming

These rules are the same on every platform, because the server checks them. Each SDK checks them first: Flutter throws `InvalidEventException`, the web, React Native, iOS and Android SDKs drop the bad event or property, and the server libraries return it in `rejected`.

- Event names are lowercase letters, digits, dots and underscores, start with a letter, and are at most 64 characters: `signup.completed`, `checkout.started`.
- Use `area.action` in the past tense for things that happened.
- Property keys are lowercase snake_case, at most 40 characters, at most 40 properties per event.
- Property values are a string (up to 256 characters), number, boolean or null. No nested objects or lists.
- Keys that name money or secrets are refused on the device and on the server: amount, fee, rate, price, balance, revenue, volume, usd, total, cost, salary, pin, password, passcode, secret, token, otp, cvv, card, ssn, bvn, nin, iban, account, routing, credential, mnemonic, seed and passport, alone or as a word inside the key (`order_total`, `card_number`). Keys are checked word by word, so words that only contain those letters, such as `feedback` or `accounting_view`, are fine. FT.Engage tracks people and behaviour, not money or secrets. The one exception is the `revenue` of an event, which the app passes on purpose: `track('purchase.completed', revenue: Revenue(250000, 'NGN'))` in Flutter, `engage.track('purchase.completed', {}, { revenue: { amount: 250000, currency: 'NGN' } })` on the web. The amount is in the smallest unit of the currency, so 250000 kobo is ₦2,500. It is kept apart from `props` so the platform can total it, and is never taken from text.
- Do not put personal data such as names, emails or phone numbers in event names or properties.

## What was bought: `sku`

The event that earned money can say what was bought in a `sku` property. FT.Engage reads it to show which products sell, which are bought together and how demand is moving.

- The name is exactly `sku`, in lower case, and the value is a string of at most 256 characters.
- Use the code the product has in your catalogue, so the console can show its name. A code that is not in the catalogue is shown as it is.
- Only events that also carry `revenue` are counted. A `sku` on any other event is kept as an ordinary property and counts nothing.
- One event carries one product. For an order with several, send one event for each product, each with its own `revenue` (and, from a server, its own `eventId`), so no money is counted twice.
- Never put a person, a card or an account number in it.

```js
engage.track('purchase.completed', { sku: 'data-5gb' }, { revenue: { amount: 250000, currency: 'NGN' } });
```

```swift
await engage.track("purchase.completed", ["sku": "data-5gb"], revenue: try Revenue(250000, "NGN"))
```

```kotlin
engage.track("purchase.completed", mapOf("sku" to "data-5gb"), Revenue(250000, "NGN"))
```

## KYC steps

KYC rescue in the console uses the events your app sends at each verification step. Use one event per step, in the order people go through them, for example:

| Step | Event |
|---|---|
| Opened verification | `kyc.started` |
| Sent their BVN or NIN | `kyc.bvn_submitted` |
| Took the selfie | `kyc.selfie_taken` |
| Verified | `kyc.verified` |

Send the step only once it has happened, and never put the BVN, NIN or any result in a property; `bvn` and `nin` keys are refused anyway. When verification fails, report it with `reportIssue` and the kind `kyc_failed`, as in [Issues](issues.md), or show the error on screen and let automatic issues pick it up. The console then tells the person why it stopped, in plain words.

```ts
engage.track('kyc.bvn_submitted');
await engage.reportIssue('kyc_failed', { code: 'wrong_credentials', message: 'The name on your BVN does not match' });
```
