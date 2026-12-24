import { fromBase64, sealCall, secureRandom } from './envelope.ts';
import type { EnvelopeKey } from './envelope.ts';
import { checkPinned, sealRequired } from './seal_policy.ts';
import type { SealPolicy } from './seal_policy.ts';

export type Reply = { status: number; text?: () => Promise<string>; json?: () => Promise<unknown> };
export type SealFetch = (url: string, init: { method: string; headers: Record<string, string>; body?: string }) => Promise<Reply>;

type Loaded = (EnvelopeKey & { skew: number }) | 'off';

/** An error from a proxy or load balancer need not be JSON; its status still reaches the caller. */
const readWire = (raw: string): { error?: string; iv?: string; ct?: string } => {
  try {
    const value = JSON.parse(raw) as unknown;
    return typeof value === 'object' && value !== null ? value : {};
  } catch {
    return {};
  }
};

const sealing = new WeakSet<SealFetch>();

/** True for a fetch this file made, so it is never sealed a second time. */
export const isSealed = (fetch: unknown): boolean => sealing.has(fetch as SealFetch);

/**
 * Wraps a fetch so every call to the API goes sealed through one endpoint: the path, query, key and body are inside,
 * and the answer comes back sealed. A 2xx answer that is not sealed is refused. Falls back to plain calls only when
 * the server has no key (404) or this runtime has no secure random source, and never when the policy requires sealing.
 * A key that cannot be fetched, or is not one of the pinned keys, fails the call.
 */
export const sealedFetch = (endpoint: string, base: SealFetch, now: () => number = () => Date.now(), policy: SealPolicy = {}): SealFetch => {
  const root = endpoint.replace(/\/+$/, '');
  const random = secureRandom();
  let loaded: Promise<Loaded> | null = null;

  const load = async (): Promise<Loaded> => {
    const res = await base(`${root}/v1/envelope/key`, { method: 'GET', headers: {} });
    if (res.status === 404) {
      if (sealRequired(policy)) throw new Error('envelope_required');
      return 'off';
    }
    if (res.status !== 200 || !res.text) throw new Error('envelope_key_unavailable');
    const body = JSON.parse(await res.text()) as { kid: string; publicKey: string; now?: number };
    checkPinned(body.publicKey, policy);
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
    if (!random && sealRequired(policy)) throw new Error('envelope_no_random');
    if (k === 'off' || !random) return base(url, init);
    const { 'content-type': _type, ...headers } = Object.fromEntries(Object.entries(init.headers).map(([n, v]) => [n.toLowerCase(), v]));
    const sealed = sealCall(k, { m: init.method, p: url.slice(root.length), h: headers, ...(init.body !== undefined ? { b: JSON.parse(init.body) as unknown } : {}) }, { now: now() + k.skew, random });
    const res = await base(`${root}/v1/x`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(sealed.envelope) });
    const raw = res.text ? await res.text() : '{}';
    const wire = readWire(raw);
    if (res.status !== 200 || !wire.iv || !wire.ct) {
      if (!retried && (wire.error === 'stale_request' || wire.error === 'invalid_envelope')) return run(url, init, true);
      // Only the server holding the key can seal an answer, so a success that is not sealed did not come from it.
      if (res.status >= 200 && res.status < 300) throw new Error('unsealed_reply');
      return { status: res.status, text: async () => raw };
    }
    const inner = sealed.open({ iv: wire.iv, ct: wire.ct });
    const body = inner.x ?? JSON.stringify(inner.b ?? {});
    return { status: inner.s, text: async () => body, json: async () => JSON.parse(body) as unknown };
  };

  const send: SealFetch = (url, init) => (url.startsWith(`${root}/`) ? run(url, init, false) : base(url, init));
  sealing.add(send);
  return send;
};
