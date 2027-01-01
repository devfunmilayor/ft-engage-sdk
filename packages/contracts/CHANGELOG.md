# Changelog

## Unreleased

- Messenger: new `chat_help`, `chat_help_article` and `chat_mute_request` schemas. `chat_features` may carry `topics`, `mute`, `mutedChats` and `emailCopy`, and `chat_send` a `topicId` on the message that opens a chat. All are optional, and every feature is off unless the project switches it on. Deploy the server with these before an app uses them.

## 0.44.0

- Chat tickets and message reactions: new `chat_tickets`, `chat_ticket_item` and `chat_reaction` schemas and fixtures. `chat_features` may carry `tickets` and `reactions`, `chat_overview` a ticket figure and `chat_message` its reactions. All are optional, and both features are off unless the project switches them on. Deploy the server with these before an app uses them.

## 0.43.0

- Messenger chat: new `chat_*` schemas and fixtures (features, badges, state, history, calls, inbox, tour, screen requests). `chat_session` may answer `paused` with `features` and `badges`, and `chat_session_request` may carry `client.messenger`; `chat_message` system events add `call`. Deploy the server with these before an app opens the messenger.
- Each part of an in-app message (heading, text, picture, button, divider, spacer, rating, countdown, code) can have its own width, height and space above, chosen in the console. No part's size changes another's. A part is never wider than the screen, and words in a fixed height scroll. Messages without these sizes are drawn as before. Adds the optional `box` field on in-app design blocks and the `in_app_element_size` conformance fixtures.

## 0.42.0

- Edge AI recipe: names are masked in `buttons`, `fields`, `errors` and tap labels too, and every SDK carries the `person-name` model so that masking does not depend on Edge AI. No schema changes.

## 0.41.0

- Messages can be sized from the console: width and height as a share of the safe screen with limits in points, corner radius, padding, position and picture fit, with separate values for wide screens. Messages without a size draw as before. `size` in the in-app design schema and `in_app_size` fixtures.
- `in_app_design`: an optional `font` (`family`, `weight`, `size`, `lineHeight`, `letterSpacing`, `italic`) on heading, text, button, rating, countdown and code blocks. Released SDKs ignore it.
- `replay`: a `zonetap` event (the area where a secret was entered, never a point) and optional `masks` on a `frame` event (shapes and numbers only). Released SDKs send neither, so they are unaffected. Deploy the server with these before any SDK that sends them.
- `fixtures/conformance/sensitive_spans.json`: the covered parts, the same on every platform.
- `in_app_design`: `adapt` (1, resolve on the device), `style.dark` colour pairs, and `align` and `row` on every block. All optional, so released SDKs draw the same message with or without them.
- New `app_look` request schema (`POST /v1/app-look`), with fixtures.
- `fixtures/adapt`: the shared cases every adaptive resolver must pass.
- New `slot_report` request schema (`POST /v1/slots`), with fixtures.

## 0.38.0

Brings the public schemas in line with what the SDKs already send.

- `register.installedAt` and `register.appUpdatedAt`: when the phone says the app was installed and last updated (UTC).
- `replay`: the `swipe` event (from `x`, `y` to `x2`, `y2` over `d` milliseconds) and the `sensitive` privacy level on frames.
- `replay_frame.data` may be up to 900,000 characters, for the sharper pictures.
- All additions are optional, so older devices keep working.
- The wire check now also covers replay pictures, link opens, inbox actions, consent receipts and integrity reports, and the web client's own requests.

## 0.29.0

- `register.appId`: the app's package name on Android, bundle id on iOS and site hostname on web (letters, digits, dots, dashes and underscores, up to 150). Optional, so older devices and servers keep working. It lets a company see which app each install belongs to.

## 0.28.0

- Attribution: `attribution_install` takes `probable` and `osVersion` for a probable match on an iPhone first open and answers with `deepLinkValue` and `confidence`; new `attribution_open` for opens from a link, with fixtures.

## 0.27.0

- `chat_session.theme` gains `palette` and `colors` (`light` and `dark`, each with background, header, onHeader, accent, onAccent, mine, onMine, theirs, onTheirs, muted, tick and link, contrast already checked by the server).
- `chat_conversation.agentAvatarUrl`, `chat_message.authorAvatarUrl` and `meta.avatarUrl` on "joined" lines: the rep's photo. `authorName` and `agentName` are the rep's display name.
- `chat_session_request.notify`: the customer's chat notification switch.
- New `chat_rating` request schema (`conversationId`, `rating` 1 to 5, optional `comment` up to 1,000 characters); the wire check now covers ratings.
- All additions are optional, so 0.25 devices and servers keep working.

## 0.25.0

- Chat v2 schemas: `chat_session_request` and `chat_send` (what a device sends with its chat key and session), and `chat_session`, `chat_message`, `chat_conversation` and `chat_event` (what the server sends back, including every live event on the `chatEvents` subscription), with valid and invalid fixtures.
- `chat_send` takes `replyTo` only as a stored message id, never a device's clientId, and needs an uploaded attachment for pictures, voice notes and PDFs (voice notes also need their length).
- The wire check now runs the web and Dart chat engines and validates every request body they send.

## 0.22.0

- `register` gains `pushButtons`, for apps that draw notifications and their buttons themselves.
- `conformance/push_buttons.json`: how every SDK reads notification buttons and where a tap goes.

## 0.21.0

- `inbox_action` schema for marking App Inbox messages read or removing them, with fixtures.

## 0.10.0

- `replay` accepts `frame` events: a masked picture of the screen taken when the screen changes, when an error is shown (and the moment before), or when the content changes. Each names why it was taken (`screen`, `error`, `before_error`, `change`), the masking version and the privacy level. An error frame carries the masked error message as `err`. Taps are no longer part of replay; the `tap` event stays valid for older SDKs.
- Added the `replay_frame` schema: the body of `POST /v1/replay/frames`, one masked frame as WebP, JPEG or PNG, or a masked DOM snapshot on the web, base64 encoded.

## 0.9.0

- Added the `issue` schema: the body of `POST /v1/issues`, a problem a person ran into (a kind, an optional code, the masked message and screen, the request id, and the email or phone they tried). It has no field for a password, and property names that look like secrets are refused. Apps send `code`; servers send `reason` for the same `requestId`.

## 0.8.0

- A replay `f` node can carry the text of the box as a sixth item (1 to 80 characters), only for field nodes.
- Event property names that look like secrets are refused by the `event` schema.

## 0.7.0

- `identify` accepts `userHashExpiresAt` (whole seconds since 1970, 1 to 4102444800), allowed only together with `userHash`.

## 0.6.0

- Added the `attribution_install` schema: the body of `POST /v1/attribution/install` (an install id plus a referrer or an Apple token).

## 0.5.0

- Added the `unlink` schema: the body of `POST /v1/logout`, just an install id.

## 0.4.0

- Added the `replay` schema: a chunk of a wireframe session recording (screens, layout snapshots made of boxes, taps, scroll positions and app state marks). Nodes are a kind and a rectangle, never text.

## 0.3.0

- `identify` accepts an optional `userHash`, a lowercase hex HMAC-SHA256 of the user id made by your server.

## 0.2.0

- Added the `identify` schema: user id, email, phone, flat traits and per-channel marketing consent.

## 0.1.0

- First release of the event, register and batch schemas.
- Property keys must be lowercase snake_case and may not name financial values (amount, fee, rate, price, balance, revenue, volume, usd, total, cost, salary).
