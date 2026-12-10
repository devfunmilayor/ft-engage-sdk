# Changelog

## 0.27.0 (unreleased)

- In-app messages version 2 in `<EngageInApp/>`: cards, banners, sheets, full screens, carousels, image areas with hotspots and a custom layout (`onCustom`), with the same blocks as the web. Banners no longer sit in a full-screen modal, so touches around them reach your app.
- `onAction` for `openScreen`, `openUrl`, `deepLink`, `openChat` and `pushPermission` (Android 13+ asks by itself); `onCopy` for copying codes, since React Native has no clipboard of its own. `inAppController(engage, open, options)` carries the same options.
- `initEngage({ screens: [...] })` and `engage.registerScreens` tell the console which screens the app can open.
- `app.opened` is reported at every session start and when the app returns to the front.
