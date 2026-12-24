# Changelog

## 0.31.0

- New setting `ftengage.WithRequireSealed()`, off by default: a server without a key fails the call, and every reply that is not sealed is refused, whatever its status.
- `Event.Revenue` (`*ftengage.Revenue`) says how much money an event earned. The amount is in the smallest unit of the currency and is checked before anything is sent.
