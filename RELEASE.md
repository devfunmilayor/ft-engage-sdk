# Releasing v0.39.0

How versions and tags work is in [docs/versioning.md](docs/versioning.md). Run every command from a clean checkout of `main`.

## Versions

| Package | Last published | This release | Published by |
|---|---|---|---|
| `ft_engage_core`, `ft_engage_flutter`, `ft_engage_calls` | 0.38.0 | 0.39.0 | pub.dev |
| `ft_engage_firebase` | 0.38.1 | 0.39.0 | pub.dev |
| `@ft-engage/sdk` | 0.36.1 | 0.37.0 | npm |
| `@ft-engage/react-native` | 0.36.1 | 0.37.0 | npm |
| iOS `FtEngage`, Android | 0.38.1 | 0.39.0 | tag `v0.39.0` |

Not released, because they did not change: Unity, `@ft-engage/node`, and the Python, Go and PHP server libraries.

## Before you publish

- [ ] `main` holds this release and the checks in [CONTRIBUTING.md](CONTRIBUTING.md) pass.
- [ ] You are signed in: `dart pub token list`, `npm whoami`.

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
   git tag v0.39.0
   git push origin v0.39.0
   ```
4. Ask JitPack for the Android build and wait for it to pass: <https://jitpack.io/#devfunmilayor/ft-engage-sdk/v0.39.0>.
5. Write the GitHub release for `v0.39.0` with the notes below.

## Notes for iOS, Android and Unity

- Chat, calls and inbox are tied to this device: the SDK makes a secret, keeps it with the install id and sends it with its requests, so a key and an install id are no longer enough to read them. Upgrade the calls module together with the core: an older one cannot signal a call once the device has a secret.
- Once your users run this version, you can switch on the device secret requirement in the console so that devices without one are refused.

Unity did not change and has not yet been run in the Unity editor or on a device.
