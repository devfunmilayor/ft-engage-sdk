# ftengage for Go

FT.Engage for Go servers (Go 1.21 or later, standard library only). Use it with a **secret key**, on your server only.

```bash
go get github.com/devfunmilayor/ft-engage-sdk/packages/server-go@v0.30.0
```

```go
import ftengage "github.com/devfunmilayor/ft-engage-sdk/packages/server-go"

engage, err := ftengage.New(os.Getenv("ENGAGE_SECRET_KEY"), "https://engage-api-eeojamjqqa-ew.a.run.app")

_, err = engage.Track(ctx, []ftengage.Event{{EventID: ftengage.EventIDFrom("order:" + order.ID + ":shipped"), Name: "order.shipped", InstallID: installID, UserID: "user_1001", Props: map[string]any{"carrier": "dhl"}}})
_, err = engage.Identify(ctx, ftengage.Identify{InstallID: installID, UserID: "user_1001", Email: "ada@example.com", Consent: map[string]string{"email": "granted"}})
err = engage.SetConsent(ctx, "user_1001", "whatsapp", "denied")
session, err := engage.PortalSession(ctx, ftengage.PortalSessionInput{UserLabel: staff.Email, Role: "viewer", SessionMinutes: 60})
err = engage.ErasePerson(ctx, "user_1001")

identity := ftengage.SignIdentity(os.Getenv("ENGAGE_IDENTITY_SECRET"), "user_1001", 24*time.Hour, time.Now())
```

- `Track` sends up to 50 events per request, and reports `Accepted`, `Duplicates` and `Rejected` with each rejection's place in your slice.
- Server errors and rate limits are retried twice with backoff. Other errors are `*ftengage.APIError` with `Status` and `Code`.
- A public key is refused with `*ftengage.ConfigError`.
- `Get(ctx, path, query)` reads any route your key may read. Options: `WithTimeout`, `WithRetries`, `WithHTTPClient`.

## Requiring sealed calls

Off by default. With `ftengage.WithRequireSealed()` nothing is sent or accepted unsealed. It applies to `WithoutEncryption` and `WithHTTPClient` too. A reply that is not sealed is refused whatever its status, including errors from a proxy or load balancer and the server's own plain errors: the call is retried like a failed request and then returns `ftengage.ErrUnsealedReply` (or `ftengage.ErrEnvelopeRequired` when the server has no key). The one exception is a `stale_request` or `invalid_envelope` answer, which makes the library fetch the key again and retry once, and that retry must be sealed.

## Revenue

```go
_, err = engage.Track(ctx, []ftengage.Event{{EventID: ftengage.EventIDFrom("order:" + order.ID + ":paid"), Name: "purchase.completed", InstallID: installID, UserID: "user_1001", Revenue: &ftengage.Revenue{Amount: 250000, Currency: "NGN"}}}) // ₦2,500
```

An event that earned money carries `revenue`, separate from `props` (which refuse money keys such as `amount`). The amount is a whole number in the smallest unit of the currency (kobo, cents), from 0 to 1,000,000,000,000, and the currency is a three letter ISO code in capitals. A bad value returns `*ftengage.ConfigError` before anything is sent. Send the same `eventId` for the same payment, so a retry is counted once.

## What was bought

Add a `sku` property to the event that carries the revenue, with the same code the product has in your catalogue. FT.Engage then shows which products sell, which are bought together and how demand is moving. See [the `sku` convention](../../docs/event-naming.md#what-was-bought-sku).

```go
_, err = engage.Track(ctx, []ftengage.Event{{EventID: ftengage.EventIDFrom("order:" + order.ID + ":data-5gb"), Name: "purchase.completed", InstallID: installID, Props: map[string]any{"sku": "data-5gb"}, Revenue: &ftengage.Revenue{Amount: 250000, Currency: "NGN"}}})
```

## Report why a request failed

```go
res, err := client.ReportIssue(ctx, ftengage.Issue{Kind: "sign_in_failed", Reason: "upstream_timeout", RequestID: requestID, UserID: "user_1001", HTTPStatus: 504})
```

Send the same request id your app reports. When `Reason` disagrees with what the app told the person, `res.Misleading` is true and the console says so. The issue id is made from the request id (`IssueIDFrom`), so a retry is recorded once. See [issues](../../docs/issues.md).
