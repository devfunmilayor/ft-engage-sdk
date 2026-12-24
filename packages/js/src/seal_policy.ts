import { fromBase64, toBase64 } from './envelope.ts';

/** How strict sealed calls are. Both are off by default. */
export interface SealPolicy {
  /** Never send plain: a server without a key, or a runtime without a secure random source, fails the call. */
  requireSealed?: boolean;
  /** The server public keys (base64, as `GET /v1/envelope/key` gives them) the app accepts. Setting any also requires sealing. */
  pinnedServerKeys?: string[];
}

export const sealRequired = (policy: SealPolicy): boolean => policy.requireSealed === true || (policy.pinnedServerKeys?.length ?? 0) > 0;

export const checkPinned = (publicKey: string, policy: SealPolicy): void => {
  const pins = policy.pinnedServerKeys ?? [];
  if (pins.length === 0) return;
  const same = (value: string) => toBase64(fromBase64(value));
  if (!pins.map(same).includes(same(publicKey))) throw new Error('envelope_key_not_pinned');
};
