# Releasing v0.45.0

How versions and tags work is in [docs/versioning.md](docs/versioning.md). Run every command from a clean checkout of `main`.

## Versions

| Package | Last published | This release | Published by |
|---|---|---|---|
| `ft_engage_core`, `ft_engage_flutter`, `ft_engage_calls`, `ft_engage_firebase` | 0.44.0 | 0.45.0 | pub.dev |
| `@ft-engage/sdk` | 0.41.0 | 0.45.0 | npm |
| `@ft-engage/react-native` | 0.41.0 | 0.45.0 | npm |
| iOS `FtEngage`, Android | 0.44.0 | 0.45.0 | tag `v0.45.0` |

Not released, because they did not change: `@ft-engage/node`, Unity and the Python, Go and PHP server libraries. 0.44.0 was not published to npm, so the web and React Native packages move from 0.41.0 straight to 0.45.0, which also carries the 0.44.0 changes.

Unity is released on its own, as the tag `unity-v0.3.0`, with support chat. Install it from this repository with `?path=packages/unity#unity-v0.3.0`. It has not been run inside Unity.

## Before you publish

- [ ] `main` holds this release and the checks in [CONTRIBUTING.md](CONTRIBUTING.md) pass.
- [ ] You are signed in: `dart pub token list`, `npm whoami`.
- [ ] The server has the help, mute and chat copy endpoints and the `chat_*` schemas of this release. Help articles, topics, per chat mute and the emailed copy stay hidden until the project switches them on.

## Publish, in this order

1. pub.dev. Core goes first, then Flutter, then calls and Firebase.
   ```bash
   flutter pub get
   (cd packages/core && flutter pub publish)
   (cd packages/flutter && flutter pub publish)
   (cd packages/calls && flutter pub publish)
   (cd packages/firebase && flutter pub publish)
   ```
2. npm. The web SDK goes before React Native, which depends on it. Nothing builds on publish, so build first.
   ```bash
   (cd packages/js && npm ci && rm -rf dist && npm run build && npm publish --access public)
   (cd packages/react-native && npm ci && rm -rf dist && npm run build && npm publish --access public)
   ```
3. Tag.
   ```bash
   git tag v0.45.0
   git push origin v0.45.0
   ```
4. Ask JitPack for the Android build and wait for it to pass: <https://jitpack.io/#devfunmilayor/ft-engage-sdk/v0.45.0>.
5. Write the GitHub release for `v0.45.0` with the notes below.

## Notes for iOS and Android

- The messenger can show the help articles your team published, ask for a topic before a new chat, mute one chat and email a signed in customer a copy of a chat. All are off unless the project switches them on.
- A rage tap is now 3 taps within a second and 48 logical pixels, as on Flutter. This changes when `ui.rage_tap` is sent, and screen replay marks the tap that completes the burst.
