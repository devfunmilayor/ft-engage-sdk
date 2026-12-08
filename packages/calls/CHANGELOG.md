# Changelog

## Unreleased

- The side that answers now sends the offer. Before, the caller's offer could be sent before anyone was listening, and the call never connected.

## 0.23.0

- First release: `SupportCall.call(client)` and `SupportCall.answer(client, callId)` for voice calls with the team over WebRTC, with mute and hang up.
