# ft-engage/server for PHP

FT.Engage for PHP servers (PHP 8.1 or later, no extensions beyond JSON). Use it with a **secret key**, on your server only.

```bash
composer require ft-engage/server
```

```php
use FtEngage\Client;
use FtEngage\Identity;

$engage = new Client(getenv('ENGAGE_SECRET_KEY'), 'https://your-api.example.com');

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
