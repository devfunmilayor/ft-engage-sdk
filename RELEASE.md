# Releasing v0.42.0

How versions and tags work is in [docs/versioning.md](docs/versioning.md). Run every command from a clean checkout of `main`.

## Versions

| Package | Last published | This release | Published by |
|---|---|---|---|
| `ft_engage_core`, `ft_engage_flutter`, `ft_engage_calls`, `ft_engage_firebase` | 0.41.0 | 0.42.0 | pub.dev |
| `@ft-engage/sdk` | 0.39.0 | 0.40.0 | npm |
| `@ft-engage/react-native` | 0.39.0 | 0.40.0 | npm |
| iOS `FtEngage`, Android | 0.41.0 | 0.42.0 | tag `v0.42.0` |

Not released, because they did not change: `@ft-engage/node` and the Python, Go and PHP server libraries. Unity did not change.

## Before you publish

- [ ] `main` holds this release and the checks in [CONTRIBUTING.md](CONTRIBUTING.md) pass.
- [ ] You are signed in: `dart pub token list`, `npm whoami`.
- [ ] No server release is needed first: this release adds nothing to the wire format.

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
   git tag v0.42.0
   git push origin v0.42.0
   ```
4. Ask JitPack for the Android build and wait for it to pass: <https://jitpack.io/#devfunmilayor/ft-engage-sdk/v0.42.0>.
5. Write the GitHub release for `v0.42.0` with the notes below.

## Notes for iOS and Android

- Names of people are masked on the device whether or not Edge AI is on. A single name that does not follow a greeting can still be missed.
- Taps on list rows and text fields carry no label. On Android, a tap on a text field no longer reports what was typed in it.
- Inbox cards, released in 0.41.0: `InboxMessage` carries `buttons`, `category`, `pinned` and `expiresAt`.
