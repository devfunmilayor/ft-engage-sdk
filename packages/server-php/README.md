# ft-engage/server for PHP

FT.Engage for PHP servers (PHP 8.1 or later, no extensions beyond JSON). Use it with a **secret key**, on your server only.

```bash
composer require ft-engage/server
```

Or straight from GitHub: add `{"type": "vcs", "url": "https://github.com/devfunmilayor/ft-engage-sdk"}` to `repositories` in your `composer.json`, then require `ft-engage/server` `^0.38.0`.

```php
use FtEngage\Client;
use FtEngage\Identity;

$engage = new Client(getenv('ENGAGE_SECRET_KEY'), 'https://engage-api-eeojamjqqa-ew.a.run.app');

$engage->track([['eventId' => Identity::eventIdFrom("order:{$order->id}:shipped"), 'name' => 'order.shipped', 'installId' => $installId, 'userId' => 'user_1001', 'props' => ['carrier' => 'dhl']]]);
$engage->identify(['installId' => $installId, 'userId' => 'user_1001', 'email' => 'ada@example.com', 'consent' => ['email' => 'granted']]);
$engage->setConsent('user_1001', 'whatsapp', 'denied');
$url = $engage->portalSession('ada@yourcompany.example', 'viewer', 60)['url'];
$engage->erasePerson('user_1001');

$identity = Identity::sign(getenv('ENGAGE_IDENTITY_SECRET'), 'user_1001', 24 * 3600);
```

- `track` sends up to 50 events per request, and reports `accepted`, `duplicates` and `rejected` with each rejection's place in your list.
- Server errors and rate limits are retried twice with backoff. Other errors throw `FtEngage\ApiError` with `status` and `errorCode`.
- A public key is refused with `FtEngage\ConfigError`.
- `get($path, $query)` reads any route your key may read.

## Requiring sealed calls

Off by default. With `requireSealed: true` nothing is sent or accepted unsealed. It applies to a custom `transport` too. A reply that is not sealed is refused whatever its status, including errors from a proxy or load balancer and the server's own plain errors: the call is retried like a failed request and then throws `\RuntimeException('unsealed_reply')` (or `envelope_required` when the server has no key). The one exception is a `stale_request` or `invalid_envelope` answer, which makes the library fetch the key again and retry once, and that retry must be sealed.

## Revenue

```php
$engage->track([['eventId' => Identity::eventIdFrom("order:{$order->id}:paid"), 'name' => 'purchase.completed', 'installId' => $installId, 'userId' => 'user_1001', 'revenue' => ['amount' => 250000, 'currency' => 'NGN']]]); // ₦2,500
```

An event that earned money carries `revenue`, separate from `props` (which refuse money keys such as `amount`). The amount is a whole number in the smallest unit of the currency (kobo, cents), from 0 to 1,000,000,000,000, and the currency is a three letter ISO code in capitals. A bad value throws `FtEngage\ConfigError` before anything is sent. Send the same `eventId` for the same payment, so a retry is counted once.

## What was bought

Add a `sku` property to the event that carries the revenue, with the same code the product has in your catalogue. FT.Engage then shows which products sell, which are bought together and how demand is moving. See [the `sku` convention](../../docs/event-naming.md#what-was-bought-sku).

```php
$engage->track([['eventId' => Identity::eventIdFrom("order:{$order->id}:data-5gb"), 'name' => 'purchase.completed', 'installId' => $installId, 'props' => ['sku' => 'data-5gb'], 'revenue' => ['amount' => 250000, 'currency' => 'NGN']]]);
```

## Report why a request failed

```php
$engage->reportIssue(['kind' => 'sign_in_failed', 'reason' => 'upstream_timeout', 'requestId' => $requestId, 'userId' => 'user_1001', 'httpStatus' => 504]);
```

Send the same request id your app reports. When your reason disagrees with what the app told the person, the issue is marked misleading. The issue id is made from the request id (`Identity::issueIdFrom`), so a retry is recorded once. See [issues](../../docs/issues.md).
