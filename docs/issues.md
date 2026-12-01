# Issues: reach people the moment something fails

When someone hits a problem in your app, such as a sign in that says "wrong password", FT.Engage records it with who they are and the device they are on, and reaches them within a minute by push, in-app message or email. Your support team sees the record in the console's **Issues** page with the device id, email and phone, so they can call straight away.

It works in three layers. You can use any of them.

| Layer | What you do | What you get |
|---|---|---|
| Automatic | Nothing. Keep insights on. | An error shown on a sign in, sign up, code, verification, payment or transfer screen becomes an issue, on every platform. |
| From the app | Call `reportIssue` where you handle the failure. | The email or phone the person typed, your own code, the HTTP status and the request id. |
| From your server | Call `reportIssue` with the same request id and the real `reason`. | **Misleading errors**: when the app said "wrong password" but your server logged a timeout, the issue says so. |

## Report from the app

Report where you show the error. Pass what the person typed as `attemptedEmail` or `attemptedPhone`, never a password. Pass the request id your server returned (for example from an `x-request-id` header) so the server's report joins it.

**Flutter**

```dart
await engage.reportIssue(
  IssueKind.signInFailed,
  code: 'wrong_credentials',
  message: error.message,
  httpStatus: 401,
  requestId: response.headers['x-request-id'],
  attemptedEmail: emailController.text,
);
```

**Web, React and React Native**

```ts
await engage.reportIssue('sign_in_failed', {
  code: 'wrong_credentials',
  message: error.message,
  httpStatus: 401,
  requestId: response.headers.get('x-request-id') ?? undefined,
  attemptedEmail: email,
});
```

**iOS**

```swift
try await engage.reportIssue(.signInFailed, code: "wrong_credentials", message: error.localizedDescription,
                             httpStatus: 401, requestId: requestId, attemptedEmail: emailField.text)
```

**Android**

```kotlin
engage.reportIssue(IssueKind.SIGN_IN_FAILED, code = "wrong_credentials", message = error.message,
                   httpStatus = 401, requestId = requestId, attemptedEmail = emailField.text.toString())
```

Kinds: `sign_in_failed`, `sign_up_failed`, `payment_failed`, `transfer_failed`, `kyc_failed`, `otp_failed`, `request_failed`, `app_error` and `custom`. The code is your own short name in lowercase, such as `wrong_credentials`, `network` or `insufficient_funds`.

The call sends at once. If the device is offline the issue is kept (up to 20) and sent with the next flush, so it survives the app closing. In Flutter, a reply is fetched straight after and shown in the app.

## Report from your server

```js
await engage.reportIssue({ kind: 'sign_in_failed', reason: 'upstream_timeout', requestId, userId: user?.id, httpStatus: 504 });
```

The same call exists in Python (`report_issue`), Go (`ReportIssue`) and PHP (`reportIssue`). The issue id is made from the request id, so a retry is recorded once.

## What the person receives

The console's **How we respond** settings choose, for each kind, whether to reach the person, which channels to use in order (push, in-app, email), whether to stop at the first that works, how long to wait before messaging them again about the same kind, and the words. The defaults answer sign in, sign up, payment, transfer, verification and code failures on all three channels, in calm words that never ask for a password.

- **Push** goes to the device that saw the problem, when push is allowed there.
- **In-app** is shown the next time the app checks for messages, within 24 hours, once.
- **Email** goes to the address on file for that person, unless it is on your suppression list.
- Only people already known in your project are contacted. An email someone typed is used only to find that person, never as a new address to write to.
- The app never learns whether an email belongs to someone: its call returns only that the issue was recorded.

## Privacy

There is no field for a password, and none can be added: the server refuses unknown fields, and property names that look like secrets or money (password, pin, otp, token, card, bvn, nin and more) are refused on the device and on the server. The message, screen and property text are masked on the device and again on the server. Erasing a person erases their issues.

## Wire format

`POST /v1/issues` with the body in [packages/contracts/schemas/issue.schema.json](../packages/contracts/schemas/issue.schema.json). Apps use a public key and must name the install; servers use a secret key and may send `reason`.
