import { fromBase64, openStreamSession, secureRandom } from './envelope.ts';
import type { EnvelopeKey } from './envelope.ts';
import type { Socket } from './live_link.ts';

const keys = new Map<string, Promise<EnvelopeKey | null>>();

/** The server's public key, read once per host. Null when the server has none; a failure is an error, never plain. */
export const liveKey = (socketUrl: string, get: (url: string) => Promise<{ status: number; text: () => Promise<string> }> = (u) => globalThis.fetch(u)): Promise<EnvelopeKey | null> => {
  const origin = socketUrl.replace(/^wss:/, 'https:').replace(/^ws:/, 'http:').replace(/\/v1\/graphql\/ws.*$/, '');
  const url = `${origin}/v1/envelope/key`;
  let found = keys.get(url);
  if (!found) {
    found = get(url)
      .then(async (res) => {
        if (res.status === 404) return null;
        if (res.status !== 200) throw new Error('envelope_key_unavailable');
        const body = JSON.parse(await res.text()) as { kid: string; publicKey: string };
        return { kid: body.kid, publicKey: fromBase64(body.publicKey) };
      })
      .catch((e: unknown) => {
        keys.delete(url);
        throw e;
      });
    keys.set(url, found);
  }
  return found;
};

/** Wraps a socket so that, when the server has a key, it says hello and seals every frame both ways. */
export const sealedSocket = (inner: Socket, load: () => Promise<EnvelopeKey | null>, random = secureRandom()): Socket => {
  const facade: Socket = { send: () => undefined, close: () => inner.close(), onopen: null, onmessage: null, onclose: null };
  let session: ReturnType<typeof openStreamSession> | null = null;
  let ready = false;
  facade.send = (data) => inner.send(session ? session.seal(data) : data);
  inner.onclose = () => facade.onclose?.();
  inner.onopen = () => {
    load()
      .then((key) => {
        if (!key || !random) {
          ready = true;
          return facade.onopen?.();
        }
        session = openStreamSession(key, { random });
        inner.send(JSON.stringify(session.hello));
      })
      .catch(() => inner.close());
  };
  inner.onmessage = (e) => {
    if (!session) return facade.onmessage?.(e);
    if (!ready) {
      ready = true;
      return facade.onopen?.();
    }
    try {
      facade.onmessage?.({ data: session.open(String(e.data)) });
    } catch {
      inner.close();
    }
  };
  return facade;
};
