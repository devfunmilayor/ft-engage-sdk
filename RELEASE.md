# Releasing v0.45.2

How versions and tags work is in [docs/versioning.md](docs/versioning.md). Run every command from a clean checkout of `main`.

## Versions


| Package | Last published | This release | Published by |
|---|---|---|---|
| `ft_engage_core`, `ft_engage_flutter` | 0.45.0 | 0.45.2 | pub.dev |
| `@ft-engage/sdk`, `@ft-engage/react-native` | 0.41.0 | 0.45.2 | npm |
| iOS `FtEngage`, Android | 0.45.0 | 0.45.2 | tag `v0.45.2` |

`ft_engage_calls` and `ft_engage_firebase` did not change and stay on 0.45.0.

## Before you publish

- [ ] `main` holds this release and the checks in [CONTRIBUTING.md](CONTRIBUTING.md) pass.
- [ ] You are signed in: `dart pub token list`, `npm whoami`.
- [ ] The server has the help, mute and chat copy endpoints and the `chat_*` schemas of this release. Help articles, topics, per chat mute and the emailed copy stay hidden until the project switches them on.

## Publish, in this order

1. pub.dev. Core goes first, then Flutter.
   ```bash
   flutter pub get
   (cd packages/core && flutter pub publish)
   (cd packages/flutter && flutter pub publish)
   ```
2. npm. The web SDK goes before React Native, which depends on it. Nothing builds on publish, so build first.
   ```bash
   (cd packages/js && npm ci && rm -rf dist && npm run build && npm publish --access public)
   (cd packages/react-native && npm ci && rm -rf dist && npm run build && npm publish --access public)
   ```
3. Tag.
   ```bash
   git tag v0.45.2
   git push origin v0.45.2
   ```
4. Ask JitPack for the Android build and wait for it to pass: <https://jitpack.io/#devfunmilayor/ft-engage-sdk/v0.45.2>.
5. Write the GitHub release for `v0.45.2` with the notes below.

## Notes

- A refused chat list now says why and offers Try again, instead of flickering to "Sign in to chat".
- Cached chats and unsent messages are cleared when the signed in user changes.
