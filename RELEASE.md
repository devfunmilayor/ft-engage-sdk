# Releasing v0.43.0

How versions and tags work is in [docs/versioning.md](docs/versioning.md). Run every command from a clean checkout of `main`.

## Versions

| Package | Last published | This release | Published by |
|---|---|---|---|
| `ft_engage_core`, `ft_engage_flutter`, `ft_engage_calls`, `ft_engage_firebase` | 0.42.0 | 0.43.0 | pub.dev |
| `@ft-engage/sdk` | 0.40.0 | 0.41.0 | npm |
| `@ft-engage/react-native` | 0.40.0 | 0.41.0 | npm |
| iOS `FtEngage`, Android | 0.42.0 | 0.43.0 | tag `v0.43.0` |
| Unity `io.ftengage.sdk` | 0.1.1 | 0.2.0 | tag `v0.43.0` |

Not released, because they did not change: `@ft-engage/node` and the Python, Go and PHP server libraries.

## Before you publish

- [ ] `main` holds this release and the checks in [CONTRIBUTING.md](CONTRIBUTING.md) pass.
- [ ] You are signed in: `dart pub token list`, `npm whoami`.
- [ ] The server answers `GET /v1/sdk/settings`. A new install sends no screen contents until it has read it.
- [ ] The server has the messenger endpoints and the `chat_*` schemas of this release. The messenger does not work without them. The older chat screens do not need them.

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
   git tag v0.43.0
   git push origin v0.43.0
   ```
4. Ask JitPack for the Android build and wait for it to pass: <https://jitpack.io/#devfunmilayor/ft-engage-sdk/v0.43.0>.
5. Write the GitHub release for `v0.43.0` with the notes below.

## Notes for iOS and Android

- A new messenger: chats, calls, updates and help in one place, with voice calls and screen sharing. `EngageChatScreen` and `EngageChatView` work as before.
- A new project setting, off by default, masks names and addresses in screen text more strictly. A custom transport must be able to read from the server, or screen contents are never sent.
- `taskStarted`, `taskFinished` and `taskFailed` say where a task of yours begins and ends.
- Each part of an in-app message can have its own size.
