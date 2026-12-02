# App Inbox

The App Inbox keeps messages in the app until the person reads or removes them, like a notification centre. Send an **inbox** campaign from the console: it costs nothing, needs no push permission, and reaches each person once, on every device they use. Messages expire after 30 days.

Each message has a title, a body, an optional image and an optional deep link. Reading a message counts as read on the campaign.

| Platform | Read the inbox | Mark read | Remove |
|---|---|---|---|
| Flutter | `engage.inbox()`, or the ready-made `EngageInbox` widget | `engage.markInboxRead(ids)` | `engage.removeFromInbox(ids)` |
| Web and React | `engage.inbox()` | `engage.markInboxRead(ids)` | `engage.removeFromInbox(ids)` |
| React Native | `useInbox(engage)` gives `messages`, `unread`, `markRead`, `remove` and `refresh` | | |
| iOS | `await engage.inbox()` | `await engage.markInboxRead(ids)` | `await engage.removeFromInbox(ids)` |
| Android | `engage.inbox()`, off the main thread | `engage.markInboxRead(ids)` | `engage.removeFromInbox(ids)` |

```dart
EngageInbox(
  load: engage.inbox,
  markRead: engage.markInboxRead,
  remove: engage.removeFromInbox,
  onOpen: (message) {
    if (message.deepLink != null) router.go(message.deepLink!);
  },
)
```

The inbox follows consent like everything else: when the app needs consent and the person has not given it, the inbox is empty and nothing is sent.

Under the hood: `GET /v1/inbox?installId=...`, and `POST /v1/inbox/read` or `POST /v1/inbox/delete` with `{ "installId": "...", "ids": ["..."] }` (the `inbox_action` contract).
