# ft-engage for Python

FT.Engage for Python servers (Python 3.9 or later, standard library only). Use it with a **secret key**, on your server only.

```bash
pip install ft-engage
```

Or straight from GitHub: `pip install "ft-engage @ git+https://github.com/devfunmilayor/ft-engage-sdk.git@v0.30.0#subdirectory=packages/server-python"`.

```python
import os
from ft_engage import FtEngage, event_id_from, sign_identity

engage = FtEngage(os.environ["ENGAGE_SECRET_KEY"], "https://engage-api-eeojamjqqa-ew.a.run.app")

engage.track([{"eventId": event_id_from(f"order:{order.id}:shipped"), "name": "order.shipped", "installId": install_id, "userId": "user_1001", "props": {"carrier": "dhl"}}])
engage.identify(install_id, "user_1001", email="ada@example.com", consent={"email": "granted"})
engage.set_consent("user_1001", "whatsapp", "denied")
url = engage.portal_session("ada@yourcompany.example", role="viewer", session_minutes=60)["url"]
engage.erase_person("user_1001")

identity = sign_identity(os.environ["ENGAGE_IDENTITY_SECRET"], "user_1001", ttl_seconds=24 * 3600)
```

- `track` sends up to 50 events per request, and reports `accepted`, `duplicates` and `rejected` with each rejection's place in your list.
- Server errors and rate limits are retried twice with backoff. Other errors raise `EngageApiError` with `status` and `code`.
- A public key is refused with `EngageConfigError`.
- `get(path, query)` reads any route your key may read.

## Requiring sealed calls

Off by default. With `require_sealed=True` nothing is sent or accepted unsealed. It applies to a custom `transport` too. A reply that is not sealed is refused whatever its status, including errors from a proxy or load balancer and the server's own plain errors: the call is retried like a failed request and then raises `OSError('unsealed_reply')` (or `envelope_required` when the server has no key). The one exception is a `stale_request` or `invalid_envelope` answer, which makes the library fetch the key again and retry once, and that retry must be sealed.

## Revenue

```python
engage.track([{"eventId": event_id_from(f"order:{order.id}:paid"), "name": "purchase.completed", "installId": install_id, "userId": "user_1001", "revenue": {"amount": 250000, "currency": "NGN"}}])  # ₦2,500
```

An event that earned money carries `revenue`, separate from `props` (which refuse money keys such as `amount`). The amount is a whole number in the smallest unit of the currency (kobo, cents), from 0 to 1,000,000,000,000, and the currency is a three letter ISO code in capitals. A bad value raises `EngageConfigError` before anything is sent. Send the same `eventId` for the same payment, so a retry is counted once.

## What was bought

Add a `sku` property to the event that carries the revenue, with the same code the product has in your catalogue. FT.Engage then shows which products sell, which are bought together and how demand is moving. See [the `sku` convention](../../docs/event-naming.md#what-was-bought-sku).

```python
engage.track([{"eventId": event_id_from(f"order:{order.id}:data-5gb"), "name": "purchase.completed", "installId": install_id, "props": {"sku": "data-5gb"}, "revenue": {"amount": 250000, "currency": "NGN"}}])
```

## Report why a request failed

```python
engage.report_issue("sign_in_failed", reason="upstream_timeout", request_id=request_id, user_id="user_1001", http_status=504)
```

Send the same request id your app reports. When your reason disagrees with what the app told the person, the issue is marked misleading. The issue id is made from the request id (`issue_id_from`), so a retry is recorded once. See [issues](../../docs/issues.md).
