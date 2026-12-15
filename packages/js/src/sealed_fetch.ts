import { fromBase64, sealCall, secureRandom } from './envelope.ts';
import type { EnvelopeKey } from './envelope.ts';

export type Reply = { status: number; text?: () => Promise<string>; json?: () => Promise<unknown> };
export type SealFetch = (url: string, init: { method: string; headers: Record<string, string>; body?: string }) => Promise<Reply>;

type Loaded = (EnvelopeKey & { skew: number }) | 'off';

/**
 * Wraps a fetch so every call to the API goes sealed through one endpoint: the path, query, key and body are inside,
 * and the answer comes back sealed. Falls back to plain calls only when the server has no key (404) or this runtime
 * has no secure random source. A key that cannot be fetched fails the call, so nothing is sent plain by accident.
 */
export const sealedFetch = (endpoint: string, base: SealFetch, now: () => number = () => Date.now()): SealFetch => {
  const root = endpoint.replace(/\/+$/, '');
  const random = secureRandom();
  let loaded: Promise<Loaded> | null = null;

  const load = async (): Promise<Loaded> => {
    const res = await base(`${root}/v1/envelope/key`, { method: 'GET', headers: {} });
    if (res.status === 404) return 'off';
    if (res.status !== 200 || !res.text) throw new Error('envelope_key_unavailable');
    const body = JSON.parse(await res.text()) as { kid: string; publicKey: string; now?: number };
    return { kid: body.kid, publicKey: fromBase64(body.publicKey), skew: typeof body.now === 'number' ? body.now - now() : 0 };
  };

  const key = (fresh: boolean): Promise<Loaded> => {
    if (fresh || loaded === null) {
      loaded = load().catch((e: unknown) => {
        loaded = null;
        throw e;
      });
    }
    return loaded;
  };

  const run = async (url: string, init: Parameters<SealFetch>[1], retried: boolean): Promise<Reply> => {
    const k = await key(retried);
    if (k === 'off' || !random) return base(url, init);
    const { 'content-type': _type, ...headers } = Object.fromEntries(Object.entries(init.headers).map(([n, v]) => [n.toLowerCase(), v]));
    const sealed = sealCall(k, { m: init.method, p: url.slice(root.length), h: headers, ...(init.body !== undefined ? { b: JSON.parse(init.body) as unknown } : {}) }, { now: now() + k.skew, random });
    const res = await base(`${root}/v1/x`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(sealed.envelope) });
    const raw = res.text ? await res.text() : '{}';
    const wire = JSON.parse(raw) as { error?: string; iv?: string; ct?: string };
    if (res.status !== 200 || !wire.iv || !wire.ct) {
      if (!retried && (wire.error === 'stale_request' || wire.error === 'invalid_envelope')) return run(url, init, true);
      return { status: res.status, text: async () => raw };
    }
    const inner = sealed.open({ iv: wire.iv, ct: wire.ct });
    const body = inner.x ?? JSON.stringify(inner.b ?? {});
    return { status: inner.s, text: async () => body, json: async () => JSON.parse(body) as unknown };
  };

  return (url, init) => (url.startsWith(`${root}/`) ? run(url, init, false) : base(url, init));
};
