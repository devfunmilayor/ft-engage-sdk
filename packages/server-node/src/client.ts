import { sealedFetch } from './sealed_fetch.ts';
import { EngageApiError, EngageConfigError } from './errors.ts';
import { issueIdFrom } from './identity.ts';

export const SDK_VERSION = '0.31.0';

type Fetch = (url: string, init: { method: string; headers: Record<string, string>; body?: string; signal?: AbortSignal }) => Promise<{
  status: number;
  text(): Promise<string>;
}>;

export interface ServerConfig {
  secretKey: string;
  endpoint: string;
  timeoutMs?: number;
  retries?: number;
  fetch?: Fetch;
  /** Seal every call to the API. On by default with the built-in fetch; turn on with a custom fetch, or off with `false`. */
  encrypt?: boolean;
  /**
   * Never send or accept anything unsealed. Off by default. A server without a key fails the call, and so does any
   * reply that is not sealed, whatever its status. Overrides `encrypt: false` and seals through a custom fetch.
   */
  requireSealed?: boolean;
  sleep?: (ms: number) => Promise<void>;
}

export type Props = Record<string, string | number | boolean | null>;

/** Money an event earned. `amount` is in the smallest unit of the currency (kobo, cents). */
export interface Revenue {
  amount: number;
  currency: string;
}

export interface ServerEvent {
  eventId: string;
  name: string;
  installId: string;
  userId?: string;
  at?: Date | string;
  screen?: string;
  props?: Props;
  revenue?: Revenue;
}

export interface Rejection {
  index: number;
  eventId?: string;
  errors: unknown[];
}

export interface TrackResult {
  accepted: number;
  duplicates: number;
  rejected: Rejection[];
}

export type Channel = 'email' | 'whatsapp' | 'sms';
export type ConsentStatus = 'granted' | 'denied';

export interface IdentifyInput {
  installId: string;
  userId: string;
  email?: string;
  phone?: string;
  traits?: Props;
  consent?: Partial<Record<Channel, ConsentStatus>>;
}

export type IssueKind =
  | 'sign_in_failed'
  | 'sign_up_failed'
  | 'payment_failed'
  | 'transfer_failed'
  | 'kyc_failed'
  | 'otp_failed'
  | 'request_failed'
  | 'app_error'
  | 'custom';

export interface IssueInput {
  kind: IssueKind;
  reason?: string;
  requestId?: string;
  userId?: string;
  installId?: string;
  httpStatus?: number;
  message?: string;
  issueId?: string;
  at?: Date;
}

export interface IssueResult {
  ok: boolean;
  issue: string;
  misleading?: boolean;
  contacted?: Array<{ channel: 'push' | 'in_app' | 'email'; outcome: 'sent' | 'queued' | 'skipped' | 'failed'; detail: string }>;
  spike?: boolean;
  duplicate?: boolean;
}

export interface PortalSessionInput {
  userLabel: string;
  role?: 'viewer' | 'admin';
  sessionMinutes?: number;
}

export interface PortalSession {
  code: string;
  url: string | null;
  codeExpiresAt: string;
  sessionMinutes: number;
  role: 'viewer' | 'admin';
}

const checkRevenue = (r: Revenue): Revenue => {
  if (!Number.isInteger(r.amount) || r.amount < 0 || r.amount > 1e12) throw new EngageConfigError("revenue.amount must be a whole number of the currency's smallest unit, from 0 to 1,000,000,000,000");
  if (typeof r.currency !== 'string' || !/^[A-Z]{3}$/.test(r.currency)) throw new EngageConfigError('revenue.currency must be a three letter ISO code in capitals, such as NGN');
  return { amount: r.amount, currency: r.currency };
};

const BATCH = 50;
const pause = (ms: number) => new Promise<void>((resolve) => setTimeout(resolve, ms));

export class FtEngageServer {
  private readonly endpoint: string;
  private readonly send: Fetch;
  private readonly sleep: (ms: number) => Promise<void>;

  private readonly config: ServerConfig;

  constructor(config: ServerConfig) {
    this.config = config;
    if (!/^sk_(test|live)_/.test(config.secretKey ?? '')) {
      throw new EngageConfigError('FT.Engage server libraries need a secret key (sk_test_ or sk_live_). Public keys belong in apps.');
    }
    if (!/^https?:\/\//.test(config.endpoint ?? '')) throw new EngageConfigError('endpoint must be an http or https URL');
    this.endpoint = config.endpoint.replace(/\/+$/, '');
    const plain = config.fetch ?? (globalThis.fetch as unknown as Fetch);
    const seal = config.requireSealed === true || config.encrypt === true || (config.encrypt !== false && !config.fetch);
    this.send = seal ? (sealedFetch(config.endpoint, plain, undefined, config.requireSealed === true) as unknown as Fetch) : plain;
    this.sleep = config.sleep ?? pause;
  }

  async track(events: ServerEvent[]): Promise<TrackResult> {
    const total: TrackResult = { accepted: 0, duplicates: 0, rejected: [] };
    // Checked before the first batch goes, so a bad amount never leaves a list half sent.
    const revenues = events.map((e) => (e.revenue === undefined ? undefined : checkRevenue(e.revenue)));
    for (let start = 0; start < events.length; start += BATCH) {
      const batch = events.slice(start, start + BATCH).map((e, i) => ({
        eventId: e.eventId,
        name: e.name,
        installId: e.installId,
        at: e.at instanceof Date ? e.at.toISOString() : (e.at ?? new Date().toISOString()),
        ...(e.userId ? { userId: e.userId } : {}),
        ...(e.screen ? { screen: e.screen } : {}),
        props: e.props ?? {},
        ...(revenues[start + i] ? { revenue: revenues[start + i] } : {}),
      }));
      let body: TrackResult;
      try {
        body = (await this.request('POST', '/v1/events', { events: batch })) as TrackResult;
      } catch (error) {
        if (!(error instanceof EngageApiError) || error.code !== 'no_valid_events') throw error;
        body = error.body as TrackResult;
      }
      total.accepted += body.accepted ?? 0;
      total.duplicates += body.duplicates ?? 0;
      for (const r of body.rejected ?? []) total.rejected.push({ ...r, index: r.index + start });
    }
    return total;
  }

  identify(input: IdentifyInput): Promise<Record<string, unknown>> {
    return this.request('POST', '/v1/identify', input) as Promise<Record<string, unknown>>;
  }

  /**
   * Reports why a request really failed. Send the same `requestId` the app reports, and FT.Engage joins
   * the two: when your `reason` disagrees with what the app told the person, the issue is marked misleading.
   * Needs a `userId`, an `installId` or a `requestId`.
   */
  reportIssue(input: IssueInput): Promise<IssueResult> {
    if (!input.userId && !input.installId && !input.requestId) {
      throw new EngageConfigError('An issue needs a userId, an installId or a requestId.');
    }
    const { at, issueId, ...rest } = input;
    const id = issueId ?? (input.requestId ? issueIdFrom(`request:${input.requestId}:${input.kind}`) : issueIdFrom(`${Date.now()}:${Math.random()}`));
    return this.request('POST', '/v1/issues', { issueId: id, ...rest, at: (at ?? new Date()).toISOString() }) as Promise<IssueResult>;
  }

  async setConsent(userId: string, channel: Channel, status: ConsentStatus): Promise<void> {
    await this.request('PUT', `/v1/people/${encodeURIComponent(userId)}/consent/${channel}`, { status });
  }

  async erasePerson(userId: string): Promise<void> {
    await this.request('DELETE', `/v1/people/${encodeURIComponent(userId)}`);
  }

  portalSession(input: PortalSessionInput): Promise<PortalSession> {
    return this.request('POST', '/v1/portal/sessions', input) as Promise<PortalSession>;
  }

  person(userId: string): Promise<Record<string, unknown>> {
    return this.get(`/v1/people/${encodeURIComponent(userId)}`);
  }

  get(path: string, query: Record<string, string | number | undefined> = {}): Promise<Record<string, unknown>> {
    const q = Object.entries(query).filter(([, v]) => v !== undefined);
    const search = q.length ? `?${new URLSearchParams(q.map(([k, v]): [string, string] => [k, String(v)])).toString()}` : '';
    return this.request('GET', `${path}${search}`) as Promise<Record<string, unknown>>;
  }

  async request(method: string, path: string, body?: unknown): Promise<unknown> {
    const retries = this.config.retries ?? 2;
    for (let attempt = 0; ; attempt++) {
      let status = 0;
      let text = '';
      try {
        const res = await this.send(`${this.endpoint}${path}`, {
          method,
          headers: {
            authorization: `Bearer ${this.config.secretKey}`,
            'content-type': 'application/json',
            'user-agent': `ft-engage-node/${SDK_VERSION}`,
          },
          ...(body === undefined ? {} : { body: JSON.stringify(body) }),
          signal: AbortSignal.timeout(this.config.timeoutMs ?? 10_000),
        });
        status = res.status;
        text = await res.text();
      } catch (error) {
        if (attempt >= retries) throw error;
        await this.sleep(250 * 2 ** attempt);
        continue;
      }
      let parsed: unknown = {};
      try {
        parsed = text ? JSON.parse(text) : {};
      } catch {
        parsed = { error: 'invalid_response' };
      }
      if (status >= 200 && status < 300) return parsed;
      const code = (parsed as { error?: string }).error ?? 'http_error';
      const retryable = status >= 500 || (status === 429 && code !== 'quota_exceeded');
      if (!retryable || attempt >= retries) throw new EngageApiError(status, code, parsed);
      await this.sleep(250 * 2 ** attempt);
    }
  }
}
