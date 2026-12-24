# Releasing v0.38.0

How versions and tags work is in [docs/versioning.md](docs/versioning.md). Run every command from a clean checkout of `main`.

## Versions

| Package | Last published | This release | Published by |
|---|---|---|---|
| `ft_engage_core`, `ft_engage_flutter`, `ft_engage_firebase`, `ft_engage_calls` | 0.37.1 | 0.38.0 | pub.dev |
| `@ft-engage/sdk` | 0.31.0 | 0.36.0 | npm |
| `@ft-engage/react-native` | 0.31.0 | 0.36.0 | npm |
| `@ft-engage/node` | 0.30.0 | 0.31.0 | npm |
| iOS `FtEngage`, Android | tag v0.37.1 (reported 0.35.0) | 0.38.0 | tag `v0.38.0` |
| PHP `ft-engage/server` | tag v0.37.1 (reported 0.30.0) | 0.31.0 | tag `v0.38.0` |
| Python `ft-engage` | 0.30.0 | 0.31.0 | tag `v0.38.0` |
| Go `server-go` | 0.30.0 | 0.31.0 | tag `packages/server-go/v0.31.0` |
| Unity `io.ftengage.sdk` | none | 0.1.0 | tag `v0.38.0` |

`@ft-engage/contracts` is not published to npm; its schema changes are listed in its changelog under 0.38.0.

## Before you publish

- [ ] The platform that apps talk to is deployed and accepts `swipe` replay events, the `sensitive` privacy level and `revenue` on events.
- [ ] `main` holds this release and the checks in [CONTRIBUTING.md](CONTRIBUTING.md) pass.
- [ ] You are signed in: `dart pub token list`, `npm whoami`.

## Publish, in this order

1. pub.dev. Each package needs the one before it to be live.
   ```bash
   flutter pub get
   (cd packages/core && dart pub publish)
   (cd packages/flutter && flutter pub publish)
   (cd packages/firebase && flutter pub publish)
   (cd packages/calls && flutter pub publish)
   ```
2. npm. The web SDK goes before React Native, which depends on it. Nothing builds on publish, so build first.
   ```bash
   (cd packages/js && npm ci && rm -rf dist && npm run build && npm publish --access public)
   (cd packages/react-native && npm ci && rm -rf dist && npm run build && npm publish --access public)
   (cd packages/server-node && npm ci && rm -rf dist && npm run build && npm publish --access public)
   ```
3. Tags.
   ```bash
   git tag v0.38.0
   git tag packages/server-go/v0.31.0
   git push origin v0.38.0 packages/server-go/v0.31.0
   ```
4. Ask JitPack for the Android build and wait for it to pass: <https://jitpack.io/#devfunmilayor/ft-engage-sdk/v0.38.0>.
5. Ask the Go module proxy for the new version.
   ```bash
   GOPROXY=https://proxy.golang.org go list -m github.com/devfunmilayor/ft-engage-sdk/packages/server-go@v0.31.0
   ```
6. Write the GitHub release for `v0.38.0` with the notes below.

Python and PHP are installed from the tag until they are on PyPI and Packagist.

## Notes for iOS, Android and Unity

iOS and Android:

- Replay shows the real screen with only sensitive values painted over, and shows taps and swipes. Use the `inputs` privacy level for the old behaviour.
- `track` takes `revenue`.
- A refused identity hash no longer holds back queued events, and `onIdentityRefused` says why.
- New `requireSealed` and `pinnedServerKeys` settings, both off by default. A successful reply that is not sealed is refused.

Unity: first release. It has not yet been run in the Unity editor or on a device.
