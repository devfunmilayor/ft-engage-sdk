# Releasing v0.44.0

How versions and tags work is in [docs/versioning.md](docs/versioning.md). Run every command from a clean checkout of `main`.

## Versions

| Package | Last published | This release | Published by |
|---|---|---|---|
| `ft_engage_core`, `ft_engage_flutter`, `ft_engage_calls`, `ft_engage_firebase` | 0.43.0 | 0.44.0 | pub.dev |
| `@ft-engage/sdk` | 0.41.0 | 0.44.0 | npm |
| `@ft-engage/react-native` | 0.41.0 | 0.44.0 | npm |
| iOS `FtEngage`, Android | 0.43.0 | 0.44.0 | tag `v0.44.0` |

Not released, because they did not change: `@ft-engage/node`, Unity and the Python, Go and PHP server libraries. The web and React Native packages move from 0.41.0 straight to 0.44.0, so that their numbers match the other app SDKs.

## Before you publish

- [ ] `main` holds this release and the checks in [CONTRIBUTING.md](CONTRIBUTING.md) pass.
- [ ] You are signed in: `dart pub token list`, `npm whoami`.
- [ ] The server has the ticket and reaction endpoints and the `chat_*` schemas of this release. Tickets and reactions stay hidden until the project switches them on.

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
   git tag v0.44.0
   git push origin v0.44.0
   ```
4. Ask JitPack for the Android build and wait for it to pass: <https://jitpack.io/#devfunmilayor/ft-engage-sdk/v0.44.0>.
5. Write the GitHub release for `v0.44.0` with the notes below.

## Notes for iOS and Android

- The messenger can show the tickets the team raised on a chat, and customers can react to messages. Both are off unless the project switches them on.
- Chats can be pinned and searched, and on tablets and wide windows the list and the open chat sit side by side.
- A picture, voice note or file that is being sent shows how much has gone.
- The call card in a chat says how the call went.
- Error reports keep more of a long message.
