# FT.Engage SDK protocol

Every FT.Engage SDK (Flutter, JavaScript for web and React Native, Swift for iOS, Kotlin for Android) speaks the same protocol, so the platform sees the same events whatever the app is built with. This page is the contract. A new SDK is correct when it follows it.

## Keys and requests

- Apps only ever hold a **public** key (`pk_test_...` or `pk_live_...`). An SDK must refuse to start with a secret key (`sk_...`).
- Every request is `POST` or `GET` to `{endpoint}{path}` with these headers:
  - `authorization: Bearer {publicKey}`
  - `content-type: application/json`
  - `x-engage-app: {appId}`, only if the app set one
- Responses: `200` accepted. `400` and `422` mean the payload is wrong, so drop it and never retry. Anything else, or no response, means retry later with exponential backoff (2, 4, 8 ... seconds, at most 5 minutes).

## Identity of the device

- `installId`: generated once per install and stored, `^[A-Za-z0-9_-]{8,64}$`. Recommended form: `inst_` and 24 random base-36 characters.
- `POST /v1/register` with `{ installId, platform: "ios" | "android" | "web", appVersion?, sdkVersion?, timezone? (IANA, such as "Africa/Lagos"), locale?, pushStatus? ("granted" | "denied" | "unknown"), pushToken? }`. Sent on first start and whenever one of these values changes.
- `POST /v1/identify` with `{ installId, userId, email?, phone? (E.164), traits?, consent?, userHash?, userHashExpiresAt? }` when the app signs a person in.
- `POST /v1/logout` with `{ installId }` when they sign out.

## Device secret

The public or chat key and the install id can both be read by someone else, so the SDK also keeps a device secret: 32 random bytes, made on first use, stored with the install id and replaced whenever the install id is.

- Send it as the `x-engage-device-secret` header on every call made with the public key, and on `POST /v1/chat/session`.
- Send it as `deviceSecret` in `connection_init` when the live socket signs in with the public key. A chat token socket does not need it.
- Never log it, and never send it to any other host.
- A chat client given an install id by the app sends the secret already in its storage and does not make one. An app that passes its own install id and uses a different storage must pass the secret too.

The server keeps the first secret each install presents. After that the install's chat, calls and inbox answer `403 device_proof_required` to a request without it, and a project can ask for it from every install. A device that was already known and first presents a secret after the project began asking reads only what is created from then on, unless the person is verified.

## Events

`POST /v1/events` with `{ sentAt, events: [...] }`, at most 50 events per request. Each event:

```json
{ "eventId": "evt_...", "name": "transfer.sent", "installId": "inst_...", "userId": "optional", "screen": "/sendMoney", "at": "2026-11-30T10:00:00.000Z", "props": { "plan": "free" } }
```

- `eventId` is unique per event (`^[A-Za-z0-9_-]{8,64}$`) so retries never double count.
- `name` matches `^[a-z][a-z0-9_.]{0,63}$`.
- `props` has at most 40 keys, keys match `^[a-z][a-z0-9_]{0,39}$`, values are strings (at most 256 characters), numbers, booleans or null. Keys that name money (`amount`, `balance`, `price` and similar) are refused. An event that earned money says so in the separate `revenue` field instead: `{ "amount": 250000, "currency": "NGN" }`, a whole number in the smallest unit of the currency (kobo, cents) and a three letter capital ISO code. It is optional, an SDK sends it only when the app asks, and nothing is read out of free text to fill it.
- Events queue on the device (at most 1000, oldest dropped first) and survive restarts. Flush every 10 seconds, when 20 are waiting, and when the app goes to the background.

## Events every SDK sends

| Event | When | Props |
|---|---|---|
| `session.started`, `session.ended` | After 30 minutes without activity a new session starts | `sid` |
| `screen.viewed` | A screen or route opens | `sid`, `from` (the previous screen) |
| `screen.changed` | What is on screen meaningfully changes (where the platform can read it) | `sid`, `title`, `texts`, `buttons`, `fields`, `errors`, `dialog`, counts |
| `ui.tap`, `ui.rage_tap` | Taps, and 3 taps within a second and 48 logical pixels, once until the taps pause | `sid`, `x`, `y` (0 to 1), `label`, `dead` |
| `ui.error_shown` | An error message appears on screen | `sid`, `where`, `message`, `field` |
| `app.error` | An uncaught error or crash | `sid`, `type`, `message`, `frames`, `signature`, `fatal`, `trail`, `source` |
| `link.opened` | The app opens from a link | `url_host`, `source`, `medium`, `campaign`, `click_id_type` |

## Chat files

A chat message can carry one file. Ask `POST /v1/chat/uploads` with the conversation, a `kind` and the file's `type` and `size`. It returns a link to upload the bytes to, then send the message with `attachment.key`.

| kind | types | largest |
|---|---|---|
| `image` | JPEG, PNG, WebP | 10 MB |
| `voice` | AAC, M4A, WebM, Ogg | 6 MB and 5 minutes |
| `file` | PDF, plain text, CSV, Word (`.docx`), Excel (`.xlsx`), PowerPoint (`.pptx`) | 10 MB |

Anything else is refused with `type_not_allowed`, and a file over its limit with `too_large`. Documents other than PDF are always downloaded rather than opened in the browser from our storage address. The web widget, the Flutter chat screen and the Android chat screen offer files already. The iOS and React Native SDKs give you the engine, so call `sendMedia("file", ...)` from your own screen with one of the types above.

## Sealed calls

Every SDK seals its calls to the API, on top of TLS, so the network and its logs see one endpoint and ciphertext. The server's public key is read once from `GET /v1/envelope/key` (`kid`, `publicKey`, `now`). If that answers 404 the server has no key and the SDK sends plain calls as before. If it fails any other way the call fails and is retried later, so nothing is sent plain by accident.

Each call: make a fresh P-256 key, agree a secret with the server's key (ECDH, the 32-byte x coordinate), derive two keys with HKDF-SHA256 (salt `ft-engage-envelope-v1`, info `<kid>|req` and `<kid>|res`), and seal with AES-256-GCM. The plaintext is `{"m": method, "p": path and query, "h": {authorization, x-engage-app}, "b": body, "t": time in ms (server clock), "n": 12-byte random nonce}`, in that key order, preceded by its length as 4 big-endian bytes and padded with zeros to 256 bytes or the next power of two. The authenticated data is `ft-engage-envelope-v1|req|<kid>|<epk>` (the reply uses `res` and ends with `|<n>`). The call is posted to `POST /v1/x` as `{"v":1,"kid","epk","iv","ct"}` and the answer is `{"v":1,"iv","ct"}` holding `{"s": status, "b": body}`. A 400 with `stale_request` or `invalid_envelope` means the clock or key moved: fetch the key again and retry once.

The shared test vector (`packages/*/test/fixtures/envelope_vector.json` and its copies) is produced by the server's own code; every SDK must reproduce its request bytes exactly and open its reply. Live sockets (`/v1/graphql/ws`) use the same key: read `GET /v1/envelope/key` from the socket's host (`ws`/`wss` becomes `http`/`https`), open the socket, and send `{"t":"hello","v":1,"kid","epk"}` first. The server answers `{"t":"ready"}`; every frame after that, both ways, is one AES-256-GCM message (base64 of ciphertext plus tag, padded like calls) under HKDF keys with info `<kid>|ws-up` and `<kid>|ws-down`, nonce 4 zero bytes then the frame number as 8 big-endian bytes, and authenticated data `ft-engage-envelope-v1|ws-up|<kid>|<epk>|<n>` (`ws-down` for the other direction). The vector file has `stream.hello`, `stream.up` and `stream.down` frames. With no key (404) the socket stays plain; a key that cannot be fetched closes the socket.

Set `encrypt: false` (`encrypt = false` on Kotlin and Swift configs) to turn sealing off.

### Unsealed replies

A server that opens a call always answers 200 with a sealed body; the real status is inside it. So an SDK refuses any 2xx answer to a sealed call that is not sealed, and treats it like a failed request (queued data is kept and tried again). A sign-in page from a public Wi-Fi network or a proxy is one example. Answers that are not 2xx can be unsealed and are passed on with their status, because they are normal: the server itself answers `invalid_envelope`, `stale_request`, `replayed_request`, `body_too_large` and `try_again` in plain, a server with its keys removed answers 404 on `/v1/x`, and load balancers answer 429, 502 and 503 with their own pages. On live sockets the only unsealed frame is `{"t":"ready"}`; every later frame must open.

### Requiring sealing and pinning the server key

Both are off by default.

- `requireSealed` turns off the plain fallback. A 404 from the key endpoint (or, in JavaScript, no secure random source) fails the call, and the socket closes. It also overrides `encrypt: false` and seals through a custom fetch or transport.
- `pinnedServerKeys` is a list of the `publicKey` values the app accepts. Any other key fails the call. Setting it also requires sealing, since otherwise a 404 would get round the pin.

| SDK | Settings |
| --- | --- |
| JavaScript and React Native | `requireSealed`, `pinnedServerKeys` on the config and on `FtEngageChat.start` |
| Flutter | `requireSealed`, `pinnedServerKeys` on `FtEngage.init` |
| Dart | `seal: SealPolicy(...)` on `EngageConfig` and on `FtEngageChat.start` |
| Android | `requireSealed`, `pinnedServerKeys` on `EngageConfig`; `seal = SealPolicy(...)` on `FtEngageChat.start` |
| iOS | `requireSealed`, `pinnedServerKeys` on `EngageConfig`; `seal: SealPolicy(...)` on `FtEngageChat.start` |
| Unity | `RequireSealed`, `PinnedServerKeys` on `EngageConfig` |
| Node server | `requireSealed` on the config |
| Go server | `WithRequireSealed()` |
| Python server | `require_sealed=True` |
| PHP server | `requireSealed: true` |

The server libraries are stricter in one way: with the setting on they also refuse unsealed answers that are not 2xx, including the server's own plain errors, apart from the one retry after `stale_request` or `invalid_envelope`. With it off they pass every unsealed answer on with its status, including a 2xx. They have no `pinnedServerKeys`.

A chat started on its own, not from the main SDK object, does not see the main settings: pass them to it as well. A custom chat transport cannot be sealed: Dart and Android refuse it when sealing is required, and iOS then uses it for media uploads only. An iOS custom transport must also conform to `EngageReader` and `EngageExchanger`, and a Dart one to `ReadTransport`, or the SDK refuses to start.

Take the key to pin from whoever runs the server, over a channel you trust: `GET /v1/envelope/key`, field `publicKey`. The server hands out the first key in `ENGAGE_ENVELOPE_KEYS` and accepts all of them. To change keys, first release an app that pins the old and the new key, then put the new key first. App versions that do not have the new pin stop sending when the server changes, and keep their data queued until updated, within the queue's limit.

### What this protects, and what it does not

Sealing alone keeps the path, token and body of API calls out of logs and proxies that see inside TLS, and lets the SDK know a successful answer came from whoever holds the key it was given. It takes that key on trust from the same connection, so someone who can break TLS can hand out their own key or answer 404. `requireSealed` stops the 404 route only. Pinning stops both: such a person can then neither read a call nor forge a successful answer.

None of these settings protect against:

- Unsealed error answers. Someone on the path can fake a 4xx or 5xx, block or delay calls, and an SDK may drop data it believes the server rejected.
- Traffic that does not go through a sealed call: media uploads and downloads at storage links, in-app and push images, voice and screen streams, and, unless `requireSealed` is on, the server libraries (Node, Go, Python, PHP).
- Learning that the app talks to the server, how often, and roughly how much (bodies are padded to size steps).
- A device, app or server that is itself compromised. On the web, anyone who can change the page's script can also remove the settings.

## Masking

Before any screen text, error message or label leaves the device:

- email addresses become `•••@•••`
- amounts of money (`₦12,500.00`, `USD 40`) become `₦•••`
- any run of four or more digits becomes dots
- field values are never read; only whether a field is filled

The server masks again on arrival. Areas the app marks as sensitive are never read.

## Errors

`app.error` carries `type` (the error class), `message` (masked, at most 200 characters), `frames` (up to 5 of the app's own stack frames, joined with ` < `), `signature` (a stable hash of type and first app frame, 8 hex characters, used to group) and `trail` (the last steps, such as `/topUpAmount > tap Continue > saw Enter an amount`). The same signature is reported at most once a minute and 25 times a session. The app's existing crash reporter must keep working.

## Issues

`POST /v1/issues` reports a problem the person ran into, with the body in `issue.schema.json`: an `issueId` (`iss_` and 24 lowercase letters or digits on the device), the install, a `kind`, an optional lowercase `code`, the masked `message` (at most 300 characters), the `screen`, `httpStatus`, `requestId`, and the email or phone the person typed if they are well formed. There is no password field. Property names that look like secrets or money are refused, and string values are masked. An SDK sends it at once, keeps up to 20 that could not be sent in storage under `issues`, and sends them after identify and before events on the next flush. 200, 201, 400 and 404 end a retry. A server sends `reason` with a secret key, and an issue id made from the request id. See [issues.md](issues.md).

## Where people come from

When the app opens from a link, the SDK reads `utm_source`, `utm_medium`, `utm_campaign` and ad click ids: `fbclid` (Meta), `ttclid` (TikTok), `ScCid` (Snapchat), `gclid` (Google), `twclid` (X) and `li_fat_id` (LinkedIn). It sends `link.opened` with the source, medium, campaign and which click id was present. The click id value itself is kept on the device and sent only with `POST /v1/attribution/install` as part of `referrer` (`utm_source=...&fbclid=...`), so the platform can report conversions to that ad network.

The native, Flutter and React Native SDKs also report where the install came from once per install, after `POST /v1/register` succeeds: the Google Play install referrer on Android (when the app includes Google's install referrer library) and the AdServices token on iOS 14.3 and later, as `referrer` or `appleToken` on `POST /v1/attribution/install`. It is kept in storage under `install_source` until the server answers 200 or 400, and then `install_source.done` is set. Because the transport does not read the answer, an Apple token is sent up to 3 times at least 30 seconds apart, since Apple can take a moment to know about a new install; the server ignores repeats once the install is attributed. `forget()` clears both keys. Flutter and React Native keep `install_source.done` and `install_source.tries` instead, and try a source the server cannot match yet (404) on the next two launches.

## Consent and forgetting

Nothing is sent until the app allows collection when it requires consent. `forget()` deletes the queue, the identity and the install id, and the next start is a new install.
