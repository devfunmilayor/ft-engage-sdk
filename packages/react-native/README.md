# @ft-engage/react-native

FT.Engage for React Native. It follows the shared [SDK protocol](../../docs/PROTOCOL.md).

```bash
npm install @ft-engage/react-native @react-native-async-storage/async-storage
```

```tsx
import { initEngage, trackNavigation } from '@ft-engage/react-native';

const { engage } = await initEngage({ publicKey: 'pk_test_...', endpoint: 'https://your-api.example.com', appVersion: '1.0.0' });

<NavigationContainer
  ref={navigationRef}
  onReady={() => trackNavigation(engage, navigationRef.getRootState())}
  onStateChange={() => trackNavigation(engage, navigationRef.getRootState())}
>
```

`initEngage` keeps the event queue in AsyncStorage, flushes when the app goes to the background, reports crashes and uncaught errors with the trail of what the person did (your existing crash handler still runs), and reads the deep link that opened the app for UTM tags and ad click ids. Report what is on a screen with `engage.content({ title, texts, buttons, fields, errors })` and taps with `engage.tap({ x, y, label })`. Text is masked on the device.

## Report issues

```ts
await engage.reportIssue('sign_in_failed', { code: 'wrong_credentials', screen: 'SignIn', requestId, attemptedEmail: email });
```

The same call as the web client, kept in AsyncStorage while offline. See [issues](../../docs/issues.md).
