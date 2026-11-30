# @ft-engage/node

FT.Engage for Node.js servers (Node 18 or later, no dependencies). Use it with a **secret key**, on your server only.

```bash
npm install @ft-engage/node
```

```ts
import { FtEngageServer, eventIdFrom, signIdentity } from '@ft-engage/node';

const engage = new FtEngageServer({ secretKey: process.env.ENGAGE_SECRET_KEY!, endpoint: 'https://your-api.example.com' });

await engage.track([{ eventId: eventIdFrom(`order:${order.id}:shipped`), name: 'order.shipped', installId, userId: 'user_1001', props: { carrier: 'dhl' } }]);
await engage.identify({ installId, userId: 'user_1001', email: 'ada@example.com', consent: { email: 'granted' } });
await engage.setConsent('user_1001', 'whatsapp', 'denied');
const { url } = await engage.portalSession({ userLabel: staff.email, role: 'viewer', sessionMinutes: 60 });
await engage.erasePerson('user_1001');

const identity = signIdentity(process.env.ENGAGE_IDENTITY_SECRET!, 'user_1001', 24 * 3600);
```

- `track` sends up to 50 events per request, and reports `accepted`, `duplicates` and `rejected` with each rejection's place in your list.
- Server errors and rate limits are retried twice with backoff. Other errors throw `EngageApiError` with `status` and `code`.
- A public key is refused with `EngageConfigError`.
- `get(path, query)` reads any route your key may read, for example `get('/v1/people', { q: 'user_1', limit: 20 })`.
