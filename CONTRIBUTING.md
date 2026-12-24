# Contributing

1. Open an issue before large changes.
2. Branch from `main`, keep changes small, and open a pull request.
3. Run the checks for every package you touched before you push. CI runs all of them.
4. The wire format lives in `packages/contracts`. A change to a schema needs valid and invalid fixtures and a changelog entry, and every SDK that sends that payload must keep passing `npm run verify:wire`.
5. A change that every SDK should share, such as masking or a new event, lands in all of them together, with a note in the [protocol](docs/PROTOCOL.md).
6. By contributing you agree your work is licensed under Apache-2.0.

## Checks

**Contracts and wire format**

```bash
npm install
npm run test:contracts
npm run verify:wire
```

**Flutter and Dart** (`packages/core`, `packages/flutter`, `packages/firebase`, `example`)

```bash
flutter pub get
dart format --output=none --set-exit-if-changed packages example
flutter analyze --fatal-infos
(cd packages/core && dart test)
(cd packages/flutter && flutter test)
(cd packages/firebase && flutter test)
(cd example && flutter test)
```

**Web and React Native** (`packages/js`, `packages/react-native`)

```bash
(cd packages/js && npm ci && npx tsc --noEmit && npm test && npm run build)
(cd packages/react-native && npm ci && npx tsc --noEmit && npm test)
```

**iOS** (`packages/ios`, built from the root `Package.swift`)

```bash
swift test
```

**Android** (`packages/android`)

```bash
(cd packages/android && ./gradlew :ftengage:testDebugUnitTest :ftengage:assembleRelease)
```

**Unity** (`packages/unity`, needs the .NET 8 SDK, not Unity)

```bash
sh packages/unity/Tests~/run.sh
```

**Server libraries**

```bash
(cd packages/server-node && npm ci && npx tsc --noEmit && npm test)
(cd packages/server-python && PYTHONPATH=src python3 -m unittest discover -s tests)
(cd packages/server-go && gofmt -l . && go vet ./... && go test ./...)
php packages/server-php/tests/run.php
```

The server libraries check their identity hash against `packages/contracts/fixtures/identity_hash_vectors.json`. A new server library must do the same.

**Before you push**

```bash
bash tools/leak_scan.sh
```
