# App integrity

FT.Engage checks the device and your app once a day and reports a risk score from 0 to 100, with a platform
attestation where one is set up. The console shows the risk on each device and issue, and a project can flag or
drop events from high-risk installs.

This raises the cost of abusing your app and tells you when it happens. It cannot prevent a determined attacker
with full control of a device; treat the score as evidence, not proof.

| Check | Weight | Where |
|---|---|---|
| `hooked`: Frida, Xposed, Substrate or injected libraries | 45 | Android, iOS, Flutter, React Native |
| `tampered`: the app was re-signed or its id changed | 40 | Android, iOS, React Native |
| `automation`: a browser driven by WebDriver, Playwright or similar | 40 | Web |
| `root` / `jailbreak` | 35 | Android, iOS, Flutter, React Native |
| `headless`: a browser with no screen | 30 | Web |
| `debugger` attached | 25 | Android, iOS, React Native |
| `emulator` / `simulator` | 20 | Android, iOS, Flutter, React Native |
| `untrusted_installer`: not installed from a known store | 10 | Android, React Native |
| `dev_build`: a debug or development build | 5 | Android, iOS, Flutter |

The score is the sum, up to 100. Below 30 is low, below 60 medium, 60 and above high. When the band changes, the
SDK tracks `app.integrity` with `risk`, `band`, `checks` and `verified`.

## Turn it on

| Platform | Setting |
|---|---|
| Flutter | `FtEngage.init(..., integrity: true, integrityToken: ...)` |
| Web and React | `FtEngage.init({ ..., integrity: true })` |
| React Native | `initEngage({ ..., integrity: true, appIdentity, playCloudProjectNumber })` |
| iOS | `config.integrity = true` and `config.bundleId = "..."` |
| Android | `EngageConfig(..., integrity = true, signatureSha256 = "...", playCloudProjectNumber = ...)` with `FtEngageAndroid.start` |

## Attestation

- **iOS, App Attest**: on by default where the device supports it. The first report carries an attestation of a
  key kept in the Secure Enclave; later ones carry an assertion. Add your Team ID and bundle id in the console.
- **Android, Play Integrity**: add `com.google.android.play:integrity` to your app, link a Google Cloud project in
  Play Console, pass its number, and upload a service account that can decode tokens in the console.
- **Flutter**: pass `integrityToken`, a function that returns the token from your Play Integrity or App Attest
  plugin for the challenge it is given.

Each report is bound to a one-time challenge from FT.Engage, so a token cannot be replayed.
