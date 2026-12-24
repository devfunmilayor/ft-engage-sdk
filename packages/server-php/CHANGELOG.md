# Changelog

## 0.31.0

- New setting `requireSealed: true`, off by default: a server without a key fails the call, and every reply that is not sealed is refused, whatever its status.
- `track` events can carry `'revenue' => ['amount' => ..., 'currency' => ...]`. The amount is in the smallest unit of the currency and is checked before anything is sent.
