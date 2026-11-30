# @ft-engage/sdk

FT.Engage for the web, and the core of `@ft-engage/react-native`. It follows the shared [SDK protocol](../../docs/PROTOCOL.md).

```bash
npm install @ft-engage/sdk
```

```ts
import { FtEngage, browserStorage } from '@ft-engage/sdk';
import { autoTrack } from '@ft-engage/sdk/web';

const engage = await FtEngage.init({
  publicKey: 'pk_test_...',
  endpoint: 'https://your-api.example.com',
  platform: 'web',
  appVersion: '1.0.0',
  storage: browserStorage(),
});
autoTrack(engage);

await engage.identify('user_1001', { email: 'ada@example.com' });
engage.track('transfer.sent', { method: 'bank' });
```

`autoTrack` records route changes as screens, clicks with their button or link text (and clicks that hit nothing), uncaught errors and promise rejections, the link that opened the page (UTM tags and Meta, TikTok, Snapchat, Google, X and LinkedIn click ids), and what is on the page in words: the heading, text, buttons, form fields (filled or not, never their values), alerts and dialogs. Everything is masked before it leaves the browser: emails, amounts of money and runs of four or more digits. Add `data-engage-sensitive` to any element to keep it out entirely. Turn parts off with `autoTrack(engage, { content: false, taps: false })`.
