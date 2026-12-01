# ft_engage_flutter

Flutter plugin for FT.Engage. It stores state in encrypted Hive CE boxes, tracks app lifecycle events, registers the device and reports push permission state.

```dart
final engage = await FtEngage.init(
  publicKey: 'pk_live_...',
  endpoint: Uri.parse('https://your-api.example.com'),
);
await engage.identify('user_1001');
await engage.track('signup.completed', props: {'plan': 'free'});
```

Built on `ft_engage_core`. See the repository docs for the API reference and privacy notes.

## Report issues

```dart
await engage.reportIssue(IssueKind.signInFailed, code: 'wrong_credentials', httpStatus: 401, requestId: requestId, attemptedEmail: email);
```

Records a problem the person just hit and, when they are known in your project, reaches them within a minute by push, in-app message or email; the reply is fetched at once and shown by `EngageInApp`. Never pass a password. Errors shown on sign in, payment and verification screens become issues on their own. See [issues](https://github.com/devfunmilayor/ft-engage-sdk/blob/main/docs/issues.md).

## Other platforms

FT.Engage also has SDKs for the web and React (`@ft-engage/sdk`), React Native (`@ft-engage/react-native`), native iOS (Swift) and native Android (Kotlin), and server libraries for Node.js, Python, Go and PHP, all on one protocol. See the [repository README](https://github.com/devfunmilayor/ft-engage-sdk#pick-your-platform).
