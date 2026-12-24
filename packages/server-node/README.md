# @ft-engage/node

FT.Engage for Node.js servers (Node 18 or later, no dependencies). Use it with a **secret key**, on your server only.

```bash
npm install @ft-engage/node
```

```ts
import { FtEngageServer, eventIdFrom, signIdentity } from '@ft-engage/node';

const engage = new FtEngageServer({ secretKey: process.env.ENGAGE_SECRET_KEY!, endpoint: 'https://engage-api-eeojamjqqa-ew.a.run.app' });

await engage.track([{ eventId: eventIdFrom(`order:${order.id}:shipped`), name: 'order.shipped', installId, userId: 'user_1001', props: { carrier: 'dhl' } }]);
await engage.identify({ installId, userId: 'user_1001', email: 'ada@example.com', consent: { email: 'granted' } });
await engage.setConsent('user_1001', 'whatsapp', 'denied');
const { url } = await engage.portalSession({ userLabel: staff.email, role: 'viewer', sessionMinutes: 60 });
await engage.erasePerson('user_1001');

const identity = signIdentity(process.env.ENGAGE_IDENTITY_SECRET!, 'user_1001', 24 * 3600);
```

- `track` sends up to 50 events per request, and reports `accepted`, `duplicates` and `rejected` with each rejection's place in your list.
- Server errors and rate limits are retried twice with backoff. Other errors throw `EngageApiError` with `status` and `code`.
- A public key is refused with `EngageConfigError`.
- `get(path, query)` reads any route your key may read, for example `get('/v1/people', { q: 'user_1', limit: 20 })`.

## Requiring sealed calls

Off by default. With `requireSealed: true` nothing is sent or accepted unsealed. It applies to `encrypt: false` and a custom `fetch` too. A reply that is not sealed is refused whatever its status, including errors from a proxy or load balancer and the server's own plain errors: the call is retried like a failed request and then throws `Error('unsealed_reply')` (or `envelope_required` when the server has no key). The one exception is a `stale_request` or `invalid_envelope` answer, which makes the library fetch the key again and retry once, and that retry must be sealed.

## Revenue

```ts
await engage.track([{ eventId: eventIdFrom(`order:${order.id}:paid`), name: 'purchase.completed', installId, userId: 'user_1001', revenue: { amount: 250000, currency: 'NGN' } }]); // ₦2,500
```

An event that earned money carries `revenue`, separate from `props` (which refuse money keys such as `amount`). The amount is a whole number in the smallest unit of the currency (kobo, cents), from 0 to 1,000,000,000,000, and the currency is a three letter ISO code in capitals. A bad value throws `EngageConfigError` before anything is sent. Send the same `eventId` for the same payment, so a retry is counted once.

## What was bought

Add a `sku` property to the event that carries the revenue, with the same code the product has in your catalogue. FT.Engage then shows which products sell, which are bought together and how demand is moving. See [the `sku` convention](../../docs/event-naming.md#what-was-bought-sku).

```js
await engage.track([{ eventId: eventIdFrom(`order:${order.id}:data-5gb`), name: 'purchase.completed', installId, props: { sku: 'data-5gb' }, revenue: { amount: 250000, currency: 'NGN' } }]);
```

## Report why a request failed

```ts
await engage.reportIssue({ kind: 'sign_in_failed', reason: 'upstream_timeout', requestId, userId: 'user_1001', httpStatus: 504 });
```

Send the same `requestId` your app reports with `reportIssue`. When your `reason` disagrees with what the app told the person, the issue is marked misleading in the console. The issue id is made from the request id (`issueIdFrom`), so a retry is recorded once. See [issues](../../docs/issues.md).
