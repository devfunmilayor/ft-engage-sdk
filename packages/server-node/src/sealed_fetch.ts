import { sealCall } from './envelope.ts';
import type { EnvelopeKey } from './envelope.ts';

export type Reply = { status: number; text(): Promise<string> };
export type SealFetch = (url: string, init: { method: string; headers: Record<string, string>; body?: string; signal?: AbortSignal }) => Promise<Reply>;

type Loaded = (EnvelopeKey & { skew: number }) | 'off';

/**
 * Wraps a fetch so every call to the API goes sealed through one endpoint, with the path, query, secret key and body
 * inside. Falls back to plain calls only when the server has no key (404); a key that cannot be fetched fails the call. With `requireSealed` there is no fallback,
 * and any reply that is not sealed is refused, whatever its status.
 */
export const sealedFetch = (endpoint: string, base: SealFetch, now: () => number = () => Date.now(), requireSealed = false): SealFetch => {
  const off = (): Loaded => {
    if (requireSealed) throw new Error('envelope_required');
    return 'off';
  };
  const root = endpoint.replace(/\/+$/, '');
  let loaded: Promise<Loaded> | null = null;
  const load = async (): Promise<Loaded> => {
    const res = await base(`${root}/v1/envelope/key`, { method: 'GET', headers: {} });
    if (res.status === 404) return off();
    if (res.status !== 200) throw new Error('envelope_key_unavailable');
    const body = JSON.parse(await res.text()) as { kid: string; publicKey: string; now?: number };
    if (typeof body.kid !== 'string' || typeof body.publicKey !== 'string') return off();
    return { kid: body.kid, publicKey: Buffer.from(body.publicKey, 'base64'), skew: typeof body.now === 'number' ? body.now - now() : 0 };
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
    if (k === 'off') return base(url, init);
    const headers = Object.fromEntries(Object.entries(init.headers).filter(([n]) => n.toLowerCase() !== 'content-type').map(([n, v]) => [n.toLowerCase(), v]));
    const sealed = sealCall(k, { m: init.method, p: url.slice(root.length), h: headers, ...(init.body !== undefined ? { b: JSON.parse(init.body) as unknown } : {}) }, { now: now() + k.skew });
    const res = await base(`${root}/v1/x`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(sealed.envelope), ...(init.signal ? { signal: init.signal } : {}) });
    const raw = await res.text();
    let wire: { error?: string; iv?: string; ct?: string };
    try {
      wire = (JSON.parse(raw) ?? {}) as typeof wire;
    } catch (error) {
      if (!requireSealed) throw error;
      wire = {};
    }
    if (res.status !== 200 || !wire.iv || !wire.ct) {
      if (!retried && (wire.error === 'stale_request' || wire.error === 'invalid_envelope')) return run(url, init, true);
      if (requireSealed) throw new Error('unsealed_reply');
      return { status: res.status, text: async () => raw };
    }
    const inner = sealed.open({ iv: wire.iv, ct: wire.ct });
    const text = inner.x ?? JSON.stringify(inner.b ?? {});
    return { status: inner.s, text: async () => text };
  };
  return (url, init) => (url.startsWith(`${root}/`) ? run(url, init, false) : base(url, init));
};
