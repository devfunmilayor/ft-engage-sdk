/** The persisted Sync operation: one request per flush instead of one per kind of pending work. */
export const SYNC_OPERATION = 'Sync.v1';

export interface SyncDone {
  register: boolean;
  logout: boolean;
  identify: boolean;
  consents: number;
  issues: number;
  events: boolean;
  identifyError?: string | null;
}

export type SyncOutcome =
  | { kind: 'ok'; done: SyncDone; stopped: { step: string; status: number } | null }
  | { kind: 'unsupported' }
  | { kind: 'failed' };

/** Reads a Sync response. Anything that is not a Sync answer means the server predates it, so the SDK falls back to REST. */
export const readSync = (status: number, text: string | null): SyncOutcome => {
  if (status === 404) return { kind: 'unsupported' };
  if (status >= 500 || status === 429 || status === 401 || status === 403) return { kind: 'failed' };
  let parsed: { data?: { sync?: { done?: SyncDone; stopped?: { step: string; status: number } | null } }; errors?: Array<{ message?: string }> };
  try {
    parsed = JSON.parse(text ?? '');
  } catch {
    return status === 200 ? { kind: 'unsupported' } : { kind: 'failed' };
  }
  const done = parsed?.data?.sync?.done;
  if (status === 200 && done && typeof done.consents === 'number') return { kind: 'ok', done, stopped: parsed.data!.sync!.stopped ?? null };
  if (status === 200 || status === 400 || parsed?.errors) return { kind: 'unsupported' };
  return { kind: 'failed' };
};
