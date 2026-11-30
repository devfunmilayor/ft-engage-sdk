# Versioning

Every package follows semantic versioning. A release is tagged `vMAJOR.MINOR.PATCH` in this repository, and each package keeps its own version, so a package that did not change keeps its number.

| Packages | Published to | Version comes from |
|---|---|---|
| `ft_engage_core`, `ft_engage_flutter`, `ft_engage_firebase` | pub.dev | `pubspec.yaml`, released together |
| `@ft-engage/sdk`, `@ft-engage/react-native`, `@ft-engage/node` | npm | each `package.json` |
| iOS `FtEngage` | Swift Package Manager | the repository tag |
| Android | JitPack | the repository tag |
| Python `ft-engage` | PyPI | `pyproject.toml` |
| Go `ftengage` | the Go module proxy | the tag `packages/server-go/vX.Y.Z` |
| PHP `ft-engage/server` | Packagist | the repository tag |

Every SDK reports its version when it registers a device, and the console's Installs page shows which devices run an older one.

- Patch: fixes with no API or wire change.
- Minor: new features and new optional fields in the wire format.
- Major: breaking API changes or a wire change that older servers cannot read.

Before 1.0.0, minor versions may include small breaking changes, and each is listed in the changelog.

The wire format in `packages/contracts` is versioned on its own and changes only by adding optional fields within a major version. Servers must ignore nothing silently: unknown fields are rejected, so new fields ship with a server release first.
