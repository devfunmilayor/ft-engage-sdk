# Changelog

## 0.27.0 (unreleased)

- In-app messages version 2: designs with cards, banners, sheets, full screens, carousels (dots, swipe, arrow keys), image areas with up to four tappable hotspots and a custom layout (`onCustom`). Blocks: heading, text, image, buttons (primary, secondary, text, up to three actions each), divider, spacer, rating, countdown and a copyable code. Style overrides, animations, light and dark mode and reduced motion are respected; Esc closes, Tab stays inside dialogs.
- `onAction(action)` on `mountInApp` and `autoTrack({ inAppOptions })` for `openScreen`, `openUrl`, `deepLink`, `openChat` and `pushPermission`; `close`, `page`, `track` and `copy` run in the SDK. Script and data links never open. The old `open(url)` option still works. Exports `EngageAction`, `runActions`, `parseAction`, `safeUrl` and `fillRoute`.
- `engage.registerScreens([{ route, name }])` tells the console which screens the app can open (`/v1/app/routes`), once per list, quietly offline.
- Messages are chosen by `priority` first, then the most recently updated. A message in the holdout is never shown; the SDK reports `inapp.held` once for it.
- A tap on a button or image area is reported once per message as `inapp.clicked` with the `button` label; a button that only closes or turns a page counts as a dismissal.
- `app.opened` is reported at every session start and when the page comes back to the front. Before, only `session.started` was sent, so messages triggered by "App opened" never showed on the web.
