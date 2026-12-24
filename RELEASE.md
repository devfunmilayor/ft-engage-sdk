# Releasing v0.38.1

How versions and tags work is in [docs/versioning.md](docs/versioning.md). Run every command from a clean checkout of `main`.

## Versions

| Package | Last published | This release | Published by |
|---|---|---|---|
| `ft_engage_firebase` | 0.38.0 | 0.38.1 | pub.dev |
| `@ft-engage/sdk` | 0.36.0 | 0.36.1 | npm |
| `@ft-engage/react-native` | 0.36.0 | 0.36.1 | npm |
| iOS `FtEngage`, Android | 0.38.0 | 0.38.1 | tag `v0.38.1` |
| Unity `io.ftengage.sdk` | 0.1.0 | 0.1.1 | tag `v0.38.1` |

Not released, because they did not change: `ft_engage_core`, `ft_engage_flutter`, `ft_engage_calls`, `@ft-engage/node`, and the Python, Go and PHP server libraries.

## Before you publish

- [ ] `main` holds this release and the checks in [CONTRIBUTING.md](CONTRIBUTING.md) pass.
- [ ] You are signed in: `dart pub token list`, `npm whoami`.

## Publish, in this order

1. pub.dev.
   ```bash
   flutter pub get
   (cd packages/firebase && flutter pub publish)
   ```
2. npm. The web SDK goes before React Native, which depends on it. Nothing builds on publish, so build first.
   ```bash
   (cd packages/js && npm ci && rm -rf dist && npm run build && npm publish --access public)
   (cd packages/react-native && npm ci && rm -rf dist && npm run build && npm publish --access public)
   ```
3. Tag.
   ```bash
   git tag v0.38.1
   git push origin v0.38.1
   ```
4. Ask JitPack for the Android build and wait for it to pass: <https://jitpack.io/#devfunmilayor/ft-engage-sdk/v0.38.1>.
5. Write the GitHub release for `v0.38.1` with the notes below.

## Notes for iOS, Android and Unity

- Reporting the push status without a token no longer discards the stored token, unless the status is denied.
- The token is sent only while the status is granted, as the register contract requires.
- Android: the person's answer to the in-app notification prompt is now reported when the app's screen comes back.

Unity has not yet been run in the Unity editor or on a device.
