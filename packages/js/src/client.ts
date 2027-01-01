import { DEVICE_SECRET_HEADER, deviceSecret } from './device_secret.ts';
import { sealedFetch } from './sealed_fetch.ts';
import { sealRequired } from './seal_policy.ts';
import type { SealPolicy } from './seal_policy.ts';
import { FtEngageChat } from './chat/engine.ts';
import type { ChatUser, Fetch as ChatFetch } from './chat/types.ts';
import { SYNC_OPERATION, readSync, type SyncOutcome } from './sync.ts';
import { normaliseContent } from './digest.ts';
import type { ScreenContent } from './digest.ts';
import { Trail, errorReport } from './errors.ts';
import { newEventId, newInstallId, newSessionId } from './ids.ts';
import { buildIssue } from './issues.ts';
import type { IssueDetails, IssueKind } from './issues.ts';
import { InAppEngine, SLOT_ID } from './in_app.ts';
import { appLookBody } from './app_look.ts';
import type { EngageAppLook, LookColors } from './app_look.ts';
import { StruggleTracker, browserModel, explainError, hideNames, loadModels, maskNames } from './edge_ai.ts';
import type { EdgeModels, Explanation, OnDeviceModel } from './edge_ai.ts';
import { FrameUploader, MASKING_VERSION, ReplayChunks, browserUnmetered, frameDefaults, hashDistance, newFrameId } from './frames.ts';
import type { CapturedFrame, FrameConfig, FrameReason, Zone } from './frames.ts';
import { bandOf, browserChecks, riskOf } from './integrity.ts';
import type { IntegrityCheck, IntegrityResult, TokenProvider } from './integrity.ts';
import { readLink } from './links.ts';
import { pushSend, pushTarget } from './push.ts';
import { parseInbox } from './inbox.ts';
import type { Inbox } from './inbox.ts';
import { redactText } from './redact.ts';
import { shownText } from './screen_text.ts';
import { SCREEN_SETTINGS_PATH, ScreenRules } from './screen_rules.ts';
import { MemoryStorage } from './storage.ts';
import type { KeyValueStorage } from './storage.ts';
import { parseSupportChat, watchSupportChat } from './support_chat.ts';
import type { Handoff, SupportChat } from './support_chat.ts';
import { LiveLink } from './live_link.ts';
import { SupportCall } from './support_call.ts';
import { DeepLinkHub, deepLinkFromBody } from './deep_link.ts';
import type { EngageDeepLink } from './deep_link.ts';

export const SDK_VERSION = '0.44.0';

/** What this SDK draws, told to the server with the in-app feed: adaptive designs (1) and slots (2). */
const RENDERER = 4;

type SlotSeen = { id: string; screen?: string; width?: number; height?: number };

const readJson = <T>(raw: string | null, fallback: T): T => {
  try {
    return raw === null ? fallback : ((JSON.parse(raw) as T | null) ?? fallback);
  } catch {
    return fallback;
  }
};

type Value = string | number | boolean | null;
type Props = Record<string, Value>;
const sealedSend = (config: EngageConfig): Fetch => {
  const plain: Fetch = config.fetch ?? ((url, init) => globalThis.fetch(url, init));
  const seal = sealRequired(config) || config.encrypt === true || (config.encrypt !== false && !config.fetch);
  return seal ? sealedFetch(config.endpoint, plain, config.now ? () => config.now!().getTime() : undefined, config) : plain;
};

type Fetch = (url: string, init: { method: string; headers: Record<string, string>; body?: string }) => Promise<{ status: number; text?: () => Promise<string> }>;

export interface EngageConfig extends SealPolicy {
  publicKey: string;
  endpoint: string;
  /** The live socket (wss://.../v1/graphql/ws) for support chat replies the moment they are sent. */
  liveEndpoint?: string;
  platform: 'ios' | 'android' | 'web';
  appVersion?: string;
  appId?: string;
  storage?: KeyValueStorage;
  fetch?: Fetch;
  /** Seal every call to the API. On by default with the built-in fetch; turn on with a custom fetch, or off with `false`. */
  encrypt?: boolean;
  now?: () => Date;
  batchSize?: number;
  flushIntervalMs?: number | null;
  maxQueue?: number;
  requireConsent?: boolean;
  timezone?: string;
  locale?: string;
  sessionTimeoutMs?: number;
  /**
   * Set when your app draws notifications itself and shows their buttons, for example with Notifee in React
   * Native. Android pushes with buttons then arrive as data for you to draw. Browsers show buttons on their own.
   */
  pushButtons?: boolean;
  /** In-app messages built in the console. On by default; draw them with `mountInApp` or your own UI. */
  inApp?: boolean;
  /**
   * Send the app's brand colours, font names and shapes so the console can preview messages in them. On by default;
   * `false` stops the upload, messages still match your app.
   */
  shareDesign?: boolean;
  /** Which kind of build this is. A debug build's look never replaces a release one. */
  build?: 'release' | 'debug';
  /** Set by the React Native package so reports name the SDK that drew. */
  sdk?: 'web' | 'react-native';
  /**
   * Called when the server refused the identity proof, with the reason. The app goes on sending anonymously; call
   * `identify` again with a fresh `userHash`.
   */
  onIdentityRefused?: (reason: string) => void;
  /** Send each flush as one GraphQL Sync request (default). False keeps the older one-request-per-kind REST calls. */
  sync?: boolean;
  /**
   * On an iPhone first open with nothing else to go on (React Native), ask FT.Engage to match the install to a recent
   * link click by network and OS version. Matches are labelled `probable`. On by default; false attributes only exact signals.
   */
  probableMatching?: boolean;
  /** The hosts of your FT.Engage links (such as `acme.links.example`). On the web, `autoTrack` reports a page opened on one of them. */
  linkDomains?: string[];
  /** Real-screen frames and replay, masked on the device. Off until set. */
  frames?: FrameConfig;
  /** Whether the device is on Wi-Fi. The browser's own reading by default. */
  unmetered?: () => boolean;
  /**
   * Engage Edge AI: models on the device that read what a screen is for, what an error means and when the
   * person is struggling, and mask names. Only labels and scores are sent, never text. Off until set.
   */
  ai?: boolean;
  /** The language model `explain` uses. The browser's built-in one by default; null to always use the prepared help. */
  helpModel?: OnDeviceModel | null;
  /**
   * App integrity: checks the device and the app once a day and reports a risk score with a platform attestation
   * when `token` gives one. `checks` replaces the browser's own checks (React Native passes the native ones).
   */
  integrity?: boolean | { checks?: () => Promise<IntegrityCheck[]> | IntegrityCheck[]; token?: TokenProvider; auto?: boolean };
}

/** A consent receipt: what the person chose, when, and a link where they can see it. */
export interface ConsentReceipt {
  id: string;
  purpose: string;
  status: 'granted' | 'denied';
  at: string;
  url: string | null;
}

export type ContentChange = { kind: 'none' } | { kind: 'changed' } | { kind: 'error'; message: string };

const NAME = /^[a-z][a-z0-9_.]{0,63}$/;
const KEY = /^[a-z][a-z0-9_]{0,39}$/;
const MONEY_KEY = /(^|_)(amount|amounts|fee|fees|rate|rates|price|prices|balance|balances|revenue|volume|usd|total|cost|salary)($|_)/;

export interface Revenue {
  amount: number;
  currency: string;
}

const checkRevenue = (r: Revenue): Revenue => {
  if (!Number.isInteger(r.amount) || r.amount < 0 || r.amount > 1e12) throw new RangeError('revenue.amount must be a whole number of the currency\'s smallest unit, from 0 to 1,000,000,000,000');
  if (!/^[A-Z]{3}$/.test(r.currency)) throw new RangeError('revenue.currency must be a three letter ISO code in capitals, such as NGN');
  return { amount: r.amount, currency: r.currency };
};

export const cleanProps = (props: Record<string, unknown> = {}): Props => {
  const out: Props = {};
  for (const [k, v] of Object.entries(props)) {
    if (Object.keys(out).length >= 40 || !KEY.test(k) || MONEY_KEY.test(k)) continue;
    if (typeof v === 'string') out[k] = v.slice(0, 256);
    else if (typeof v === 'number' && Number.isFinite(v)) out[k] = v;
    else if (typeof v === 'boolean' || v === null) out[k] = v;
  }
  return out;
};

export class FtEngage {
  private installId = '';
  private deviceSecret = '';
  private queue: Record<string, unknown>[] = [];
  private pendingRegister: Record<string, unknown> | null = null;
  private pendingIdentify: Record<string, unknown> | null = null;
  private pendingLogout = false;
  private syncOff = false;
  private pendingIssues: Record<string, unknown>[] = [];
  private pendingConsents: Record<string, unknown>[] = [];
  private userId: string | null = null;
  private renderer: number | null = null;
  private reportingLook: Promise<boolean> = Promise.resolve(false);
  private reportingSlots: Promise<boolean> = Promise.resolve(false);
  private slotsWaiting: Promise<boolean> | null = null;
  private readonly slots = new Map<string, SlotSeen>();
  private consent: boolean;
  private failures = 0;
  private retryAt = 0;
  private flushing: Promise<void> | null = null;
  private timer: ReturnType<typeof setInterval> | null = null;
  private sid: string | null = null;
  private lastActivity = 0;
  private screenName: string | null = null;
  private fingerprint: string | null = null;
  private contentOnScreen = 0;
  private shownErrors = new Set<string>();
  private reported = new Map<string, number>();
  private reportedInSession = 0;
  private taps: Array<{ x: number; y: number; at: number }> = [];
  private raging = false;
  readonly trail = new Trail();
  private readonly storage: KeyValueStorage;
  private readonly send: Fetch;
  private readonly now: () => Date;

  readonly config: EngageConfig;
  /** Decides which in-app message to show, or null with `inApp: false`. */
  inApp: InAppEngine | null = null;
  private replay = new ReplayChunks();
  private uploader: FrameUploader | null = null;
  private replayOff = false;
  private framesThisVisit = 0;
  private lastFrameAt = 0;
  private lastHash: string | null = null;
  private lastClean: string | null = null;
  /** The Edge AI models in use, or null until they load or when Edge AI is off. */
  ai: EdgeModels | null = null;
  private readonly struggle = new StruggleTracker();
  private lastCode: string | null = null;
  private screensSent: string | null = null;
  /** Links the person opened or arrived through, delivered once to the app. */
  private readonly links: DeepLinkHub;
  private openedAt = 0;

  private readonly screenRules = new ScreenRules();

  private constructor(config: EngageConfig) {
    this.config = config;
    this.storage = config.storage ?? new MemoryStorage();
    this.send = sealedSend(config);
    this.now = config.now ?? (() => new Date());
    this.consent = !config.requireConsent;
    this.links = new DeepLinkHub(this.storage, this.now);
  }

  static async init(config: EngageConfig): Promise<FtEngage> {
    if (!/^pk_(test|live)_/.test(config.publicKey)) {
      throw new Error('FT.Engage needs a public key (pk_test_ or pk_live_). Never put a secret key in an app.');
    }
    const engage = new FtEngage(config);
    await engage.load();
    await engage.links.load();
    void engage.retryLinks().catch(() => undefined);
    if (config.frames) {
      engage.uploader = new FrameUploader({
        storage: engage.storage,
        now: engage.now,
        config: frameDefaults(config.frames),
        unmetered: config.unmetered ?? browserUnmetered,
        post: async (body) => {
          try {
            return await engage.post('/v1/replay/frames', body);
          } catch {
            return null;
          }
        },
      });
    }
    if (config.inApp !== false) {
      const inApp = new InAppEngine({
        storage: engage.storage,
        now: engage.now,
        track: (name, props) => engage.track(name, props),
        fetch: () => engage.fetchInApp(),
        session: () => engage.sessionId,
        consented: () => engage.consent,
      });
      await inApp.load();
      engage.inApp = inApp;
      void inApp.refresh();
    }
    if (config.ai) void engage.loadAi();
    if (config.integrity && (config.integrity === true || config.integrity.auto !== false)) void engage.checkIntegrity().catch(() => null);
    const interval = config.flushIntervalMs === undefined ? 10_000 : config.flushIntervalMs;
    if (interval !== null) engage.timer = setInterval(() => void engage.flush(), interval);
    return engage;
  }

  private async load() {
    const s = this.storage;
    await this.screenRules.load(s);
    this.installId = (await s.get('install')) ?? newInstallId();
    await s.set('install', this.installId);
    this.deviceSecret = await deviceSecret(s);
    this.queue = JSON.parse((await s.get('queue')) ?? '[]');
    this.userId = await s.get('user');
    this.renderer = (await s.get('inapp.renderer')) === String(RENDERER) ? RENDERER : null;
    for (const slot of readJson<SlotSeen[]>(await s.get('slots.seen'), [])) if (SLOT_ID.test(slot.id)) this.slots.set(slot.id, slot);
    this.pendingIssues = JSON.parse((await s.get('issues')) ?? '[]');
    this.pendingConsents = JSON.parse((await s.get('consents')) ?? '[]');
    if (this.config.requireConsent) this.consent = (await s.get('consent')) === 'granted';
    const registration = await this.registration();
    if ((await s.get('registered')) !== JSON.stringify(registration)) this.pendingRegister = registration;
  }

  /** What the company set, else the site's own address on the web, so each install says which app it came from. */
  private appId(): string | undefined {
    const found = this.config.appId ?? (this.config.platform === 'web' ? (globalThis as { location?: { hostname?: string } }).location?.hostname : undefined);
    return found && /^[A-Za-z0-9._-]{1,150}$/.test(found) ? found : undefined;
  }

  private async registration(): Promise<Record<string, unknown>> {
    const push = JSON.parse((await this.storage.get('push')) ?? 'null') as { status?: string; token?: string } | null;
    return {
      installId: this.installId,
      platform: this.config.platform,
      sdkVersion: SDK_VERSION,
      ...(this.config.appVersion ? { appVersion: this.config.appVersion } : {}),
      ...(this.appId() ? { appId: this.appId() } : {}),
      timezone: this.config.timezone ?? Intl.DateTimeFormat().resolvedOptions().timeZone,
      ...(this.config.locale ? { locale: this.config.locale } : {}),
      ...(push?.status ? { pushStatus: push.status } : {}),
      ...(push?.status === 'granted' && push.token ? { pushToken: push.token } : {}),
      ...(this.config.pushButtons ? { pushButtons: true } : {}),
    };
  }

  /**
   * Chat with the app's team (chat v2): its own key from the console, the same device and storage as analytics.
   * Works offline, sends pictures and voice notes, and shows typing, read ticks and replies. See FtEngageChat.
   */
  chat(chatKey: string, options: { user?: ChatUser } = {}): Promise<FtEngageChat> {
    return FtEngageChat.start({
      chatKey,
      endpoint: this.config.endpoint,
      ...(this.config.liveEndpoint ? { liveEndpoint: this.config.liveEndpoint } : {}),
      storage: this.storage,
      installId: this.installId,
      deviceSecret: this.deviceSecret,
      ...(options.user ? { user: options.user } : {}),
      fetch: this.send as unknown as ChatFetch,
      ...(this.config.requireSealed ? { requireSealed: true } : {}),
      ...(this.config.pinnedServerKeys ? { pinnedServerKeys: this.config.pinnedServerKeys } : {}),
    });
  }

  get id() {
    return this.installId;
  }

  get pending() {
    return this.queue.length;
  }

  get sessionId() {
    return this.sid;
  }

  async setConsent(granted: boolean) {
    this.consent = granted;
    await this.storage.set('consent', granted ? 'granted' : 'denied');
    if (!granted) {
      await this.clearQueue();
      await this.forgetReports();
    }
    if (this.screenRules.wanted) void this.refreshScreenRules();
    this.inApp?.changed();
  }

  /**
   * Reports whether this browser or device allows notifications and its push token (the Firebase Cloud
   * Messaging registration token). Kept in storage and sent with every registration, so it is never lost. A call
   * without a token keeps the one already stored, unless the status is `denied`. The token is sent only while granted.
   */
  async setPush(status: 'granted' | 'denied' | 'unknown', token?: string) {
    const write = this.pushWrite.then(async () => {
      const fresh = token && token.length >= 20 && token.length <= 4096 ? token : null;
      const kept = fresh ?? (status === 'denied' ? null : (JSON.parse((await this.storage.get('push')) ?? 'null') as { token?: string } | null)?.token);
      await this.storage.set('push', JSON.stringify({ status, ...(kept ? { token: kept } : {}) }));
    });
    this.pushWrite = write.catch(() => undefined);
    await write;
    this.pendingRegister = await this.registration();
    await this.flush(true);
  }

  /** Call with a notification's data when it arrives while the app is open. */
  pushReceived(data: Record<string, unknown>) {
    this.reportPush('push.received', data);
  }

  /**
   * Call with a notification's data when the person taps it, and the id of the button they tapped, if any.
   * Reported once per send. Returns where to go: the button's link or the campaign's deep link, if any.
   */
  pushOpened(data: Record<string, unknown>, button?: string | null): string | null {
    this.reportPush('push.opened', data, button);
    return pushTarget(data, button);
  }

  private pushWrite: Promise<unknown> = Promise.resolve();

  private openedSends = new Set<string>();

  private reportPush(name: string, data: Record<string, unknown>, button?: string | null) {
    const send = pushSend(data);
    if (send === null) return;
    if (name === 'push.opened') {
      if (this.openedSends.has(send)) return;
      this.openedSends.add(send);
    }
    const tapped = button && /^[a-z0-9_-]{1,16}$/.test(button) ? { button } : {};
    this.track(name, { send, ...tapped });
  }

  async identify(userId: string, extra: { email?: string; phone?: string; traits?: Record<string, unknown>; consent?: Record<string, boolean>; userHash?: string; userHashExpiresAt?: number } = {}) {
    this.userId = userId;
    await this.storage.set('user', userId);
    this.pendingLogout = false;
    this.pendingIdentify = { installId: this.installId, userId, ...extra, ...(extra.traits ? { traits: cleanProps(extra.traits) } : {}) };
    await this.flush();
  }

  async logout() {
    this.userId = null;
    this.pendingIdentify = null;
    this.pendingLogout = true;
    await this.storage.remove('user');
    this.trail.clear();
    await this.flush();
  }

  /**
   * Reports a problem the person just ran into, such as a failed sign in.
   * FT.Engage records it with this device and, when the person is known in
   * your project, reaches them within a minute by push, in-app message or
   * email. Pass what the person typed as `attemptedEmail` or
   * `attemptedPhone`, never a password. Resolves true once delivered;
   * otherwise it is kept and sent with the next flush.
   */
  async reportIssue(kind: IssueKind, details: IssueDetails = {}): Promise<boolean> {
    if (!this.consent) return false;
    const issue = buildIssue(this.installId, kind, details, this.now());
    this.pendingIssues = [...this.pendingIssues, issue].slice(-20);
    await this.storage.set('issues', JSON.stringify(this.pendingIssues));
    await this.flush(true);
    const delivered = !this.pendingIssues.includes(issue);
    if (kind === 'payment_failed') this.inApp?.paymentFailed();
    if (delivered) await this.inApp?.refresh(true);
    return delivered;
  }

  async forget() {
    await this.clearQueue();
    await this.inApp?.forget();
    await this.forgetReports();
    await this.links.forget();
    await this.storage.remove('links.queue');
    for (const k of ['install', 'user', 'registered', 'consent', 'referrer', 'install_source.done', 'install_source.tries', 'integrity.at', 'integrity.band']) await this.storage.remove(k);
    this.userId = null;
    this.installId = newInstallId();
    await this.storage.set('install', this.installId);
    await this.storage.remove('device.secret');
    this.deviceSecret = await deviceSecret(this.storage);
    this.pendingRegister = await this.registration();
    this.trail.clear();
    this.struggle.forget();
  }

  private active(): string {
    const now = this.now().getTime();
    const gap = this.config.sessionTimeoutMs ?? 30 * 60_000;
    if (!this.sid || now - this.lastActivity > gap) {
      if (this.sid) this.enqueue('session.ended', { sid: this.sid }, undefined, new Date(this.lastActivity));
      this.sid = newSessionId();
      this.reportedInSession = 0;
      this.reported.clear();
      this.lastActivity = now;
      this.enqueue('session.started', { sid: this.sid });
      this.enqueue('app.opened', { sid: this.sid });
      this.openedAt = now;
    }
    this.lastActivity = now;
    return this.sid;
  }

  private enqueue(name: string, props: Props, screen = this.screenName ?? undefined, at = this.now(), revenue?: Revenue) {
    if (!this.consent || !NAME.test(name)) return;
    this.queue.push({
      eventId: newEventId(),
      name,
      installId: this.installId,
      ...(this.userId ? { userId: this.userId } : {}),
      ...(screen ? { screen: screen.slice(0, 128) } : {}),
      at: at.toISOString(),
      ...(revenue ? { revenue } : {}),
      props,
    });
    this.inApp?.onEvent(name, screen ?? null);
    const max = this.config.maxQueue ?? 1000;
    if (this.queue.length > max) this.queue.splice(0, this.queue.length - max);
    void this.storage.set('queue', JSON.stringify(this.queue));
    if (this.queue.length >= (this.config.batchSize ?? 20)) void this.flush();
  }

  /**
   * Records an event. Pass `revenue` when the event earned money, such as
   * `{ amount: 250000, currency: 'NGN' }` for ₦2,500: the amount is in the
   * smallest unit of the currency, and is kept apart from the properties.
   */
  track(name: string, props: Record<string, unknown> = {}, options: { screen?: string; revenue?: Revenue } = {}) {
    this.active();
    if (name === 'app.opened' && this.now().getTime() - this.openedAt < 2000) return;
    const revenue = options.revenue === undefined ? undefined : checkRevenue(options.revenue);
    this.enqueue(name, cleanProps(props), options.screen ?? this.screenName ?? undefined, this.now(), revenue);
    if (name.startsWith('inapp.') && this.config.flushIntervalMs !== null) void this.flush().catch(() => {});
  }

  /**
   * Says where a task of yours begins and ends, such as `taskStarted('renew_licence')`, so that FT.Engage can show
   * where people stop in it. Name the task, never the person or what they typed.
   */
  taskStarted(task: string) {
    this.task(task, 'started');
  }

  taskFinished(task: string) {
    this.task(task, 'finished');
  }

  taskFailed(task: string) {
    this.task(task, 'failed');
  }

  private task(task: string, state: 'started' | 'finished' | 'failed') {
    const name = task.trim().slice(0, 48);
    if (name) this.track('ft.task', { task: name, state });
  }

  screen(name: string) {
    const clean = name.trim().slice(0, 128);
    if (!clean || clean === this.screenName) return;
    const sid = this.active();
    const from = this.screenName;
    this.endZone();
    this.screenName = clean;
    this.inApp?.screenChanged(clean);
    this.fingerprint = null;
    this.contentOnScreen = 0;
    this.shownErrors.clear();
    this.taps = [];
    this.trail.add(clean);
    this.enqueue('screen.viewed', { sid, ...(from ? { from } : {}) });
    this.checkStruggle(false);
    this.struggle.enter(clean, this.now().getTime());
    this.lastCode = null;
    this.framesThisVisit = 0;
    this.lastHash = null;
    this.lastClean = null;
    if (this.recordingFrames) this.replay.add({ k: 'screen', name: clean }, this.now());
  }

  async refreshScreenRules(): Promise<void> {
    this.screenRules.wanted = true;
    if (!this.consent) return;
    const headers: Record<string, string> = { authorization: `Bearer ${this.config.publicKey}`, [DEVICE_SECRET_HEADER]: this.deviceSecret };
    if (this.config.appId) headers['x-engage-app'] = this.config.appId;
    const url = `${this.config.endpoint.replace(/\/+$/, '')}${SCREEN_SETTINGS_PATH}`;
    await this.screenRules.refresh(this.now().getTime(), this.storage, () => this.send(url, { method: 'GET', headers }));
  }

  private amounts = false;

  /** The project's switch to show amounts in replay. Amounts are hidden until the server says otherwise. */
  get showAmounts(): boolean {
    return this.amounts;
  }

  /** Whether frames are being recorded: set in the config, consent given and replay allowed by the project. */
  get recordingFrames(): boolean {
    return Boolean(this.config.frames) && this.consent && !this.replayOff;
  }

  /** Marks the app going to the background or coming back, for replay. */
  mark(kind: 'bg' | 'fg' | 'focus') {
    if (this.recordingFrames) this.replay.add({ k: kind }, this.now());
  }

  /** Records a masked frame the platform layer took. Error frames, and the clean frame just before them, are sent at once. */
  async frameTaken(shot: CapturedFrame, why: FrameReason, error?: string): Promise<void> {
    const config = this.config.frames ? frameDefaults(this.config.frames) : null;
    const uploader = this.uploader;
    if (!config || !uploader || !this.recordingFrames || this.entering) return;
    const urgent = why === 'error';
    const t = this.now().getTime();
    if (!urgent) {
      if (this.framesThisVisit >= config.maxPerVisit || t - this.lastFrameAt < config.minGapMs) return;
      if (this.lastHash !== null && (shot.kind === 'dom' ? this.lastHash === shot.hash : hashDistance(this.lastHash, shot.hash) <= 2)) return;
    }
    const id = newFrameId();
    const placed = this.replay.add(
      {
        k: 'frame',
        id,
        w: shot.width,
        h: shot.height,
        why: this.framesThisVisit === 0 && !urgent ? 'screen' : why,
        mv: MASKING_VERSION,
        pl: config.level,
        ...(shot.kind === 'image' ? { ph: shot.hash } : {}),
        ...(urgent && error ? { err: error.slice(0, 120) } : {}),
        kind: shot.kind,
        ...(shot.masks?.length ? { masks: shot.masks.slice(0, 100) } : {}),
      },
      new Date(t),
    );
    if (!placed) return;
    this.framesThisVisit += 1;
    this.lastFrameAt = t;
    this.lastHash = shot.hash;
    const body = { installId: this.installId, sid: this.replay.sid, id, mime: shot.mime, data: shot.data, w: shot.width, h: shot.height, mv: MASKING_VERSION };
    const before = this.lastClean;
    if (!urgent) this.lastClean = id;
    if (urgent && before) await uploader.sendNow(before);
    await uploader.add(id, body, urgent);
    if (urgent) await this.flush(true);
  }

  content(content: ScreenContent): ContentChange {
    if (!this.screenName || this.entering) return { kind: 'none' };
    void this.refreshScreenRules();
    if (!this.screenRules.known) return { kind: 'none' };
    const n = normaliseContent(content, this.screenRules.strict);
    if (n.empty || n.fingerprint === this.fingerprint || this.contentOnScreen >= 30) return { kind: 'none' };
    this.fingerprint = n.fingerprint;
    this.contentOnScreen += 1;
    const sid = this.active();
    const at = this.now().getTime();
    const props: Props = { ...n.props };
    const ai = this.ai;
    if (ai?.names) for (const k of ['title', 'texts', 'buttons', 'fields', 'errors', 'dialog']) if (typeof props[k] === 'string') props[k] = maskNames(ai.names, props[k] as string);
    if (ai?.screens) {
      const kind = ai.screens.predict(['title', 'fields', 'buttons', 'texts', 'errors'].map((k) => props[k]).filter((v) => typeof v === 'string').join(' | '));
      if (this.struggle.kind === null || kind.label !== 'other') this.struggle.kind = kind.label;
      props.ai_kind = kind.label;
      props.ai_v = ai.screens.tag;
    }
    this.enqueue('screen.changed', { sid, ...props });
    let newError: string | null = null;
    for (const e of n.errors) {
      const key = `${e.where}|${e.field ?? ''}|${e.message}`;
      if (this.shownErrors.has(key)) continue;
      this.shownErrors.add(key);
      const message = ai?.names ? maskNames(ai.names, e.message) : e.message;
      this.trail.add(`saw ${message}`);
      const field = e.field && ai?.names ? maskNames(ai.names, e.field) : e.field;
      const label: Props = {};
      if (ai?.errors) {
        this.lastCode = ai.errors.predict(e.message).label;
        label.ai_code = this.lastCode;
        label.ai_v = ai.errors.tag;
        if (this.struggle.kind !== null) label.ai_kind = this.struggle.kind;
      }
      this.enqueue('ui.error_shown', { sid, where: e.where, message, ...(field ? { field } : {}), ...label });
      this.struggle.error(e.message, at);
      newError ??= message;
    }
    if (newError === null) this.struggle.changed(at);
    this.checkStruggle(true);
    return newError === null ? { kind: 'changed' } : { kind: 'error', message: newError };
  }

  private zone: string | null = null;
  private zoneIdle: ReturnType<typeof setTimeout> | undefined;

  /** Whether a secret is being entered right now. No frame is taken meanwhile. */
  get entering(): boolean {
    return this.zone !== null;
  }

  /** A touch where a secret is entered. Only the area is kept, once when entry starts and once when it ends. */
  zoneTap(zone: Zone) {
    if (!this.screenName) return;
    this.active();
    const key = zone.join(',');
    if (this.zone !== key) {
      this.endZone();
      this.zone = key;
      this.taps = [];
      this.trail.add('secure entry');
      this.addZone(key);
    }
    if (this.zoneIdle !== undefined) clearTimeout(this.zoneIdle);
    this.zoneIdle = setTimeout(() => this.endZone(), 2000);
    (this.zoneIdle as { unref?: () => void }).unref?.();
  }

  /** Ends secret entry, after a pause or on leaving the screen. */
  endZone() {
    if (this.zoneIdle !== undefined) clearTimeout(this.zoneIdle);
    this.zoneIdle = undefined;
    const key = this.zone;
    this.zone = null;
    if (key !== null) this.addZone(key);
  }

  private addZone(key: string) {
    if (!this.recordingFrames) return;
    const [x, y, w, h] = key.split(',').map(Number) as Zone;
    this.replay.add({ k: 'zonetap', zone: [x, y, Math.max(1, w), Math.max(1, h)] }, this.now());
  }

  /** Where the pointer went, in page pixels, so replay can show the movement. */
  touched(move: { k: 'tap'; x: number; y: number; dead?: true } | { k: 'swipe'; x: number; y: number; x2: number; y2: number; d: number }) {
    if (this.recordingFrames) this.replay.add(move, this.now());
  }

  private withoutNames(text: string): string {
    const hidden = hideNames(text);
    return this.ai?.names ? maskNames(this.ai.names, hidden) : hidden;
  }

  /** A tap, `x` and `y` as fractions of the viewport. `vw` and `vh` are its size, and are left out when unknown. */
  tap(tap: { x: number; y: number; label?: string | null; dead?: boolean; vw?: number; vh?: number }) {
    if (!this.screenName) return;
    const sid = this.active();
    const x = Math.round(Math.min(1, Math.max(0, tap.x)) * 1000) / 1000;
    const y = Math.round(Math.min(1, Math.max(0, tap.y)) * 1000) / 1000;
    const label = tap.label && !/^(?=.*\d)[^\p{L}]*$/u.test(tap.label) ? shownText(tap.label, this.screenRules.strict, 32, (t) => this.withoutNames(t)) : null;
    this.trail.add(label ? `tap ${label}` : 'tap');
    const size: Props = tap.vw! > 0 && tap.vh! > 0 ? { vw: Math.round(tap.vw!), vh: Math.round(tap.vh!) } : {};
    this.enqueue('ui.tap', { sid, x, y, ...size, ...(label ? { label } : {}), ...(tap.dead ? { dead: true } : {}) });
    const now = this.now().getTime();
    const burst = this.rageBurst(x, y, now, tap.vw, tap.vh);
    if (burst === null) return;
    if (this.recordingFrames) this.replay.markRage();
    this.enqueue('ui.rage_tap', { sid, x, y, taps: burst, ...size, ...(label ? { label } : {}) });
  }

  /** Three taps within a second and 48 pixels of the latest one, reported once until the taps pause. Without a size the reach is a share of the screen. */
  private rageBurst(x: number, y: number, at: number, vw?: number, vh?: number): number | null {
    this.taps = this.taps.filter((t) => at - t.at <= 1000);
    if (this.taps.length === 0) this.raging = false;
    this.taps.push({ x, y, at });
    const sized = vw! > 0 && vh! > 0;
    const near = this.taps.filter((t) => Math.hypot((t.x - x) * (sized ? vw! : 1), (t.y - y) * (sized ? vh! : 1)) <= (sized ? 48 : 0.06)).length;
    if (near < 3 || this.raging) return null;
    this.raging = true;
    return near;
  }

  error(error: unknown, options: { fatal?: boolean; source?: string } = {}) {
    const props = errorReport(error, options.fatal ?? false, this.trail.describe(), options.source ?? 'app');
    const now = this.now().getTime();
    const last = this.reported.get(props.signature);
    if ((last !== undefined && now - last < 60_000) || this.reportedInSession >= 25) return;
    this.reported.set(props.signature, now);
    this.reportedInSession += 1;
    const sid = this.active();
    this.enqueue('app.error', { sid, ...props });
  }

  async openedFrom(link: string) {
    const found = readLink(link);
    if (!found) return;
    this.track('link.opened', {
      url_host: found.host,
      source: found.source,
      medium: found.medium,
      campaign: found.campaign,
      click_id_type: found.clickIdType,
    });
    if (found.referrer && !(await this.storage.get('referrer'))) {
      await this.storage.set('referrer', found.referrer);
      await this.post('/v1/attribution/install', { installId: this.installId, referrer: found.referrer }).catch(() => undefined);
    }
  }

  /**
   * Reports where the app was installed from, once: the Google Play install referrer or the Apple Search Ads token.
   * React Native reads both itself. A source the server cannot match yet is tried again on the next two calls.
   * With `probable` (an iPhone first open that has nothing else), the install is matched to a recent link click by
   * network and the OS version in `osVersion`, asked once, on the first call only. A link that led to the install is
   * delivered once to `onDeepLink` with `deferred: true`.
   */
  async reportInstallSource(found: {
    referrer?: string | null;
    appleToken?: string | null;
    probable?: boolean;
    osVersion?: string | null;
  }): Promise<void> {
    if (!this.consent || (await this.storage.get('install_source.done'))) return;
    const tries = Number((await this.storage.get('install_source.tries')) ?? '0') || 0;
    if (tries >= 3) return;
    const referrer = found.referrer?.trim() || null;
    const appleToken = found.appleToken?.trim() || null;
    const probable = !referrer && !appleToken && found.probable === true && this.config.probableMatching !== false && tries === 0;
    if (!referrer && !appleToken && !probable) {
      await this.storage.set('install_source.done', '1');
      return;
    }
    await this.storage.set('install_source.tries', String(tries + 1));
    await this.flush(true).catch(() => undefined);
    const osVersion = found.osVersion?.trim().slice(0, 32);
    const answer = await this.postJson('/v1/attribution/install', {
      installId: this.installId,
      ...(referrer ? { referrer } : {}),
      ...(appleToken ? { appleToken } : {}),
      ...(probable ? { probable: true, ...(osVersion ? { osVersion } : {}) } : {}),
    }).catch(() => ({ status: 0, body: null }));
    if (answer.status === 200 || answer.status === 400 || probable) await this.storage.set('install_source.done', '1');
    const body = answer.body as { attributed?: boolean } | null;
    if (answer.status === 200 && body?.attributed === true && !(await this.links.deferredDone())) {
      const link = deepLinkFromBody(answer.body, true);
      if (link) {
        await this.links.markDeferred();
        await this.links.deliver(link, 'deferred');
      }
    }
  }

  /** Listens for where links lead. Returns the function that stops listening. A link that arrives earlier waits for you. */
  onDeepLink(listener: (link: EngageDeepLink) => void): () => void {
    return this.links.subscribe(listener);
  }

  /**
   * Tells FT.Engage the app was opened from `url` (a universal link or app link on your link domain) and finds out
   * where it leads. The answer also reaches `onDeepLink`. Only `https` links count. Offline, the link is kept and
   * `retryLinks` tries again, for up to a day. Resolves with the link, or null when there is none or it will be retried.
   */
  async handleLink(url: string | URL): Promise<EngageDeepLink | null> {
    const link = String(url);
    if (!/^https:\/\/\S+$/.test(link) || link.length > 1000 || !this.consent) return null;
    await this.flush(true).catch(() => undefined);
    return (await this.openLink(link, true)).link;
  }

  /** Sends the links that could not be reported earlier. */
  async retryLinks(): Promise<void> {
    if (!this.consent) return;
    const queued = await this.readLinkQueue();
    if (queued.length === 0) return;
    await this.flush(true).catch(() => undefined);
    const keep: Array<{ url: string; at: number }> = [];
    for (const item of queued) if ((await this.openLink(item.url, false)).retry) keep.push(item);
    await this.writeLinkQueue(keep);
  }

  private async openLink(url: string, queue: boolean): Promise<{ link: EngageDeepLink | null; retry: boolean }> {
    try {
      const answer = await this.postJson('/v1/attribution/open', { installId: this.installId, url });
      if (answer.status === 200) {
        const link = deepLinkFromBody(answer.body);
        if (link) await this.links.deliver(link, url);
        return { link, retry: false };
      }
      if (answer.status === 429 || answer.status >= 500) {
        if (queue) await this.queueLink(url);
        return { link: null, retry: true };
      }
      return { link: null, retry: false };
    } catch {
      if (queue) await this.queueLink(url);
      return { link: null, retry: true };
    }
  }

  private async readLinkQueue(): Promise<Array<{ url: string; at: number }>> {
    try {
      const now = this.now().getTime();
      const items = JSON.parse((await this.storage.get('links.queue')) ?? '[]') as Array<{ url?: unknown; at?: unknown }>;
      return items.filter((i): i is { url: string; at: number } => typeof i.url === 'string' && typeof i.at === 'number' && now - i.at <= 24 * 3_600_000);
    } catch {
      return [];
    }
  }

  private async writeLinkQueue(items: Array<{ url: string; at: number }>) {
    if (items.length === 0) await this.storage.remove('links.queue');
    else await this.storage.set('links.queue', JSON.stringify(items));
  }

  private async queueLink(url: string) {
    const items = await this.readLinkQueue();
    if (items.some((i) => i.url === url)) return;
    await this.writeLinkQueue([...items, { url, at: this.now().getTime() }].slice(-5));
  }

  private async clearQueue() {
    this.queue = [];
    this.replay.restart();
    this.uploader?.clear();
    this.pendingIssues = [];
    await this.storage.set('queue', '[]');
    await this.storage.set('issues', '[]');
  }

  /**
   * Records the choices a person made about how their data is used, such as `{ analytics: true, marketing_email: false }`,
   * as consent receipts the Nigeria Data Protection Act asks you to keep. Resolves with each receipt and a link the
   * person can open, or null when offline; the choices are then kept and sent with the next flush.
   */
  async recordConsent(purposes: Record<string, boolean>, options: { language?: string } = {}): Promise<ConsentReceipt[] | null> {
    const body = { installId: this.installId, ...(this.userId ? { userId: this.userId } : {}), purposes, ...(options.language ? { language: options.language } : {}) };
    await this.flush(true);
    const base = this.config.endpoint.replace(/\/+$/, '');
    const headers: Record<string, string> = { 'content-type': 'application/json', authorization: `Bearer ${this.config.publicKey}`, [DEVICE_SECRET_HEADER]: this.deviceSecret };
    if (this.config.appId) headers['x-engage-app'] = this.config.appId;
    const res = await this.send(`${base}/v1/consent`, { method: 'POST', headers, body: JSON.stringify(body) }).catch(() => null);
    if (res?.status === 200 && res.text) return (JSON.parse(await res.text()) as { receipts?: ConsentReceipt[] }).receipts ?? [];
    if (res?.status === 400) return [];
    this.pendingConsents = [...this.pendingConsents, body].slice(-20);
    await this.storage.set('consents', JSON.stringify(this.pendingConsents));
    return null;
  }

  /**
   * Checks the device and the app, gets a one-time challenge from FT.Engage, adds a platform attestation when one is
   * set up, and reports it. Runs at most once a day unless forced. Sends `app.integrity` when the risk band changes.
   */
  async checkIntegrity(force = false): Promise<IntegrityResult | null> {
    if (!this.consent) return null;
    const now = this.now().getTime();
    const last = Number((await this.storage.get('integrity.at')) ?? '0');
    if (!force && now - last < 86_400_000) return null;
    await this.flush(true);
    const option = typeof this.config.integrity === 'object' ? this.config.integrity : {};
    const checks = [...new Set(await (option.checks ? option.checks() : browserChecks()))];
    const risk = riskOf(checks);
    const base = this.config.endpoint.replace(/\/+$/, '');
    const headers: Record<string, string> = { authorization: `Bearer ${this.config.publicKey}`, [DEVICE_SECRET_HEADER]: this.deviceSecret, 'content-type': 'application/json' };
    if (this.config.appId) headers['x-engage-app'] = this.config.appId;
    let verified = false;
    let serverRisk = risk;
    try {
      const challenge = await this.send(`${base}/v1/integrity/challenge?installId=${encodeURIComponent(this.installId)}`, { method: 'GET', headers });
      if (challenge.status === 200 && challenge.text) {
        const { nonce } = JSON.parse(await challenge.text()) as { nonce: string };
        const token = option.token ? await option.token(nonce).catch(() => null) : null;
        const body = { installId: this.installId, platform: this.config.platform, nonce, checks, risk, sdkVersion: SDK_VERSION, ...(token ? { token } : {}) };
        const sent = await this.send(`${base}/v1/integrity`, { method: 'POST', headers, body: JSON.stringify(body) });
        if (sent.status === 200 && sent.text) {
          const r = JSON.parse(await sent.text()) as { risk?: number; verified?: boolean };
          if (typeof r.risk === 'number') serverRisk = r.risk;
          verified = r.verified === true;
        }
      }
    } catch {
      return null;
    }
    const band = bandOf(serverRisk);
    await this.storage.set('integrity.at', String(now));
    if ((await this.storage.get('integrity.band')) !== band) {
      await this.storage.set('integrity.band', band);
      this.track('app.integrity', { risk: serverRisk, band, checks: checks.join(',') || 'none', verified });
    }
    return { risk: serverRisk, band, checks, verified };
  }

  /** Downloads the Edge AI models the project allows, checks them and keeps them for offline use. */
  async loadAi(): Promise<EdgeModels | null> {
    const base = this.config.endpoint.replace(/\/+$/, '');
    const headers: Record<string, string> = { authorization: `Bearer ${this.config.publicKey}`, [DEVICE_SECRET_HEADER]: this.deviceSecret };
    if (this.config.appId) headers['x-engage-app'] = this.config.appId;
    const get = async (path: string) => {
      const res = await this.send(`${base}${path}`, { method: 'GET', headers });
      return { status: res.status, body: res.status === 200 && res.text ? await res.text() : null };
    };
    this.ai = await loadModels({
      manifest: () => get('/v1/models'),
      model: async (name, version) => (await get(`/v1/models/${name}/${version}`).catch(() => ({ body: null }))).body,
      get: (k) => this.storage.get(k),
      set: (k, v) => this.storage.set(k, v),
      remove: (k) => this.storage.remove(k),
    }).catch(() => null);
    return this.ai;
  }

  /**
   * Explains an error the person sees, in plain words. Uses the device's own language model when there is one
   * (Chrome's built-in model on the web) and the project's prepared help otherwise. Nothing leaves the device.
   */
  explain(message: string): Promise<Explanation> {
    const model = this.config.helpModel === undefined ? browserModel() : this.config.helpModel;
    return explainError(redactText(message, 200) ?? message, this.ai, model);
  }

  private checkStruggle(here: boolean) {
    const model = this.ai?.struggle;
    if (!model || !this.screenName || !this.sid) return;
    const score = model.score(this.struggle.input(this.now().getTime()));
    if (!this.struggle.crossed(score)) return;
    const code = this.lastCode ?? 'unknown';
    this.enqueue('ui.struggle', {
      sid: this.sid,
      score: Math.round(score * 1000) / 1000,
      ai_v: model.tag,
      ai_code: code,
      ...(this.struggle.kind ? { ai_kind: this.struggle.kind } : {}),
    });
    const help = this.ai?.help[code];
    if (here && help) this.inApp?.offerHelp(code, help);
  }

  /** The live in-app messages for this install, as the server sends them, or null when it cannot be read. */
  async fetchInApp(): Promise<string | null> {
    if (!this.consent) return null;
    await this.flush(true);
    const renderer = this.renderer === null ? '' : `&renderer=${this.renderer}`;
    const url = `${this.config.endpoint.replace(/\/+$/, '')}/v1/in-app?installId=${encodeURIComponent(this.installId)}${renderer}&opens=1`;
    const headers: Record<string, string> = { authorization: `Bearer ${this.config.publicKey}`, [DEVICE_SECRET_HEADER]: this.deviceSecret };
    if (this.config.appId) headers['x-engage-app'] = this.config.appId;
    try {
      const res = await this.send(url, { method: 'GET', headers });
      return res.status === 200 && res.text ? await res.text() : null;
    } catch {
      return null;
    }
  }

  /**
   * Says this app draws adaptive designs and slots, so the server sends it slot messages. `mountInApp`, `mountSlot`
   * and the React components call it; call it yourself only if you draw slots your own way.
   */
  drawsInApp(): void {
    if (this.renderer === RENDERER || !this.inApp) return;
    this.renderer = RENDERER;
    void this.storage.set('inapp.renderer', String(RENDERER));
    void this.inApp.refresh(true).catch(() => undefined);
  }

  private about() {
    const host = (globalThis as { location?: { hostname?: string } }).location?.hostname ?? '';
    return {
      installId: this.installId,
      platform: this.config.platform,
      sdk: this.config.sdk ?? 'web',
      sdkVersion: SDK_VERSION,
      build: this.config.build ?? (/^(localhost|127\.0\.0\.1|\[::1\]|.*\.local)$/.test(host) ? ('debug' as const) : ('release' as const)),
    };
  }

  /** A report about the app, not the person: sent without flushing queued events early. */
  private async sendReport(path: string, body: string): Promise<'sent' | 'unsupported' | 'retry'> {
    const headers: Record<string, string> = { 'content-type': 'application/json', authorization: `Bearer ${this.config.publicKey}`, [DEVICE_SECRET_HEADER]: this.deviceSecret };
    if (this.config.appId) headers['x-engage-app'] = this.config.appId;
    try {
      const res = await this.send(`${this.config.endpoint.replace(/\/+$/, '')}${path}`, { method: 'POST', headers, body });
      // A refused body stays refused, so it counts as sent.
      if ([200, 400, 413, 422].includes(res.status)) return 'sent';
      if (res.status === 404 && !(res.text ? await res.text() : '').includes('unknown_install')) return 'unsupported';
    } catch {
      return 'retry';
    }
    return 'retry';
  }

  /**
   * Tells FT.Engage the app's brand colours, type and shape, so the console can preview messages in them. Sent only
   * when it changed, at most once a day, and never without consent or with `shareDesign: false`. The last light and
   * dark colours seen are kept and sent together. Resolves true when the server took this report.
   */
  reportAppLook(look: EngageAppLook): Promise<boolean> {
    if (this.config.shareDesign === false || !this.consent) return Promise.resolve(false);
    return (this.reportingLook = this.reportingLook.then(() => this.sendLook(look).catch(() => false)));
  }

  private async sendLook(look: EngageAppLook): Promise<boolean> {
    const kept = readJson<{ light?: LookColors; dark?: LookColors; sent?: string; at?: number; stopped?: string }>(await this.storage.get('app_look'), {});
    const light = look.light ?? kept.light ?? null;
    const dark = look.dark ?? kept.dark ?? null;
    const body = appLookBody(look, { ...this.about(), appVersion: this.config.appVersion }, light, dark);
    if (!body || !this.consent) return false;
    Object.assign(kept, light ? { light } : {}, dark ? { dark } : {});
    const keep = () => this.storage.set('app_look', JSON.stringify(kept));
    await keep();
    const version = `${this.config.appVersion}|${SDK_VERSION}`;
    const encoded = JSON.stringify(body);
    const now = this.now().getTime();
    if (kept.stopped === version || kept.sent === encoded || (kept.at !== undefined && now - kept.at < 86_400_000)) return false;
    const outcome = await this.sendReport('/v1/app-look', encoded);
    if (outcome === 'retry') return false;
    if (outcome === 'unsupported') kept.stopped = version;
    else Object.assign(kept, { sent: encoded, at: now });
    await keep();
    return outcome === 'sent';
  }

  /**
   * Records a slot this app has shown and reports the list, which replaces this install's last report. Sent when a
   * slot or its screen is new, otherwise at most once a day. Slots mounted together go in one report. Resolves true
   * when the server took a report.
   */
  slotSeen(slot: { id: string; screen?: string | null; width?: number; height?: number }): Promise<boolean> {
    if (!this.consent || !SLOT_ID.test(slot.id)) return Promise.resolve(false);
    const size = (v: number | undefined) => (v !== undefined && Number.isFinite(v) && v >= 1 ? Math.min(4000, Math.round(v)) : undefined);
    const screen = (slot.screen ?? this.screenName)?.slice(0, 100);
    const before = this.slots.get(slot.id);
    const width = size(slot.width) ?? before?.width;
    const height = size(slot.height) ?? before?.height;
    this.slots.delete(slot.id);
    this.slots.set(slot.id, { id: slot.id, ...(screen ? { screen } : {}), ...(width ? { width } : {}), ...(height ? { height } : {}) });
    while (this.slots.size > 20) this.slots.delete(this.slots.keys().next().value!);
    return (this.slotsWaiting ??= new Promise<boolean>((done) => {
      setTimeout(() => {
        this.slotsWaiting = null;
        done((this.reportingSlots = this.reportingSlots.then(() => this.sendSlots().catch(() => false))));
      }, 500);
    }));
  }

  private async sendSlots(): Promise<boolean> {
    if (!this.consent || this.slots.size === 0) return false;
    const slots = [...this.slots.values()].sort((a, b) => (a.id < b.id ? -1 : 1));
    await this.storage.set('slots.seen', JSON.stringify(slots));
    const kept = readJson<{ sent?: string; at?: number; stopped?: string }>(await this.storage.get('slots.report'), {});
    const version = `${this.config.appVersion}|${SDK_VERSION}`;
    // Sizes move with the window, so only a new slot or screen is worth sending before the day is out.
    const sent = JSON.stringify(slots.map((s) => [s.id, s.screen ?? '']));
    const now = this.now().getTime();
    if (kept.stopped === version || (kept.sent === sent && kept.at !== undefined && now - kept.at < 86_400_000)) return false;
    const { appVersion } = this.config;
    const body = { v: 1, ...this.about(), ...(appVersion ? { appVersion: appVersion.slice(0, 32) } : {}), slots };
    // The server refuses a report from an install it does not know yet.
    if (this.pendingRegister) await this.flush(true);
    const outcome = await this.sendReport('/v1/slots', JSON.stringify(body));
    if (outcome === 'retry') return false;
    await this.storage.set('slots.report', JSON.stringify(outcome === 'unsupported' ? { stopped: version } : { sent, at: now }));
    return outcome === 'sent';
  }

  private async forgetReports() {
    this.slots.clear();
    for (const k of ['app_look', 'slots.seen', 'slots.report']) await this.storage.remove(k);
  }

  /** The App Inbox for this person: messages from inbox campaigns, newest first, or null when it cannot be read. */
  async inbox(): Promise<Inbox | null> {
    if (!this.consent) return null;
    await this.flush(true);
    const url = `${this.config.endpoint.replace(/\/+$/, '')}/v1/inbox?installId=${encodeURIComponent(this.installId)}`;
    const headers: Record<string, string> = { authorization: `Bearer ${this.config.publicKey}`, [DEVICE_SECRET_HEADER]: this.deviceSecret };
    if (this.config.appId) headers['x-engage-app'] = this.config.appId;
    try {
      const res = await this.send(url, { method: 'GET', headers });
      return res.status === 200 && res.text ? parseInbox(JSON.parse(await res.text())) : null;
    } catch {
      return null;
    }
  }

  private async supportCall(method: 'GET' | 'POST', path: string, body?: unknown): Promise<{ status: number; json: unknown }> {
    const url = `${this.config.endpoint.replace(/\/+$/, '')}${path}`;
    const headers: Record<string, string> = { authorization: `Bearer ${this.config.publicKey}`, [DEVICE_SECRET_HEADER]: this.deviceSecret };
    if (body !== undefined) headers['content-type'] = 'application/json';
    if (this.config.appId) headers['x-engage-app'] = this.config.appId;
    const res = await this.send(url, { method, headers, ...(body !== undefined ? { body: JSON.stringify(body) } : {}) });
    const text = res.text ? await res.text() : '';
    return { status: res.status, json: text ? JSON.parse(text) : null };
  }

  /** The customer's support chat so far, or null when it cannot be read. */
  async supportChat(): Promise<SupportChat | null> {
    try {
      const r = await this.supportCall('GET', `/v1/support/chat?installId=${encodeURIComponent(this.installId)}`);
      return r.status === 200 ? parseSupportChat(r.json) : null;
    } catch {
      return null;
    }
  }

  /** Sends a message to the app's team. The AI agent may answer at once; its reply is in the result. */
  async sendSupportMessage(body: string, options: { name?: string; email?: string; current?: SupportChat | null } = {}): Promise<SupportChat | null> {
    const text = body.trim();
    if (!text || text.length > 4000) return null;
    try {
      const r = await this.supportCall('POST', '/v1/support/chat', { installId: this.installId, body: text, name: options.name, email: options.email });
      return r.status === 200 ? parseSupportChat(r.json, options.current?.messages ?? []) : null;
    } catch {
      return null;
    }
  }

  /** "Talk to a person": hands the chat from the AI agent to the team. */
  async talkToPerson(): Promise<Handoff> {
    try {
      const r = await this.supportCall('POST', '/v1/support/chat/handoff', { installId: this.installId });
      return r.status === 200 ? 'connecting' : r.status === 402 ? 'team_unavailable' : 'failed';
    } catch {
      return 'failed';
    }
  }

  private liveLink: LiveLink | null = null;

  private link(): LiveLink | null {
    if (!this.config.liveEndpoint) return null;
    return (this.liveLink ??= new LiveLink(this.config.liveEndpoint, this.config.publicKey, this.installId, undefined, this.config, this.deviceSecret));
  }

  private callFrom(json: unknown, link: LiveLink): SupportCall {
    const r = json as { call: { id: string }; iceServers: Array<{ urls: string[]; username?: string; credential?: string }> };
    const id = r.call.id;
    return new SupportCall(link, id, r.iceServers, async () => {
      await this.supportCall('POST', `/v1/support/chat/call/${encodeURIComponent(id)}/end`, { installId: this.installId }).catch(() => undefined);
    });
  }

  /** Calls the app's team over the internet on the customer's chat. Needs liveEndpoint and a chat with an agent. */
  async callSupport(): Promise<SupportCall | null> {
    const link = this.link();
    if (!link) return null;
    const r = await this.supportCall('POST', '/v1/support/chat/call', { installId: this.installId });
    if (r.status !== 201 && r.status !== 200) return null;
    if ((r.json as { merged?: boolean }).merged === true) return this.answerSupportCall((r.json as { call: { id: string } }).call.id);
    const call = this.callFrom(r.json, link);
    await call.start(false);
    return call;
  }

  /** Answers the agent's ringing call (its id is in the live chat's `call`). */
  async answerSupportCall(callId: string): Promise<SupportCall | null> {
    const link = this.link();
    if (!link) return null;
    let r = await this.supportCall('POST', `/v1/support/chat/call/${encodeURIComponent(callId)}/answer`, { installId: this.installId });
    for (let tries = 0; tries < 8 && r.status === 409 && JSON.stringify(r.json).includes('recording_required'); tries++) {
      await new Promise((done) => setTimeout(done, 500));
      r = await this.supportCall('POST', `/v1/support/chat/call/${encodeURIComponent(callId)}/answer`, { installId: this.installId });
    }
    if (r.status !== 200) return null;
    const call = this.callFrom({ call: { id: callId }, iceServers: (r.json as { iceServers: [] }).iceServers }, link);
    await call.start(true);
    return call;
  }

  /** Pushes the chat to `onChange` while the chat screen is open; call the returned function to close it. */
  watchSupportChat(onChange: (chat: SupportChat | null) => void): () => void {
    if (!this.config.liveEndpoint) return () => undefined;
    return watchSupportChat(this.config.liveEndpoint, this.config.publicKey, this.installId, onChange, undefined, undefined, this.deviceSecret);
  }

  /** Marks inbox messages read; the campaign counts them as read. */
  async markInboxRead(ids: string[]): Promise<boolean> {
    if (!this.consent || ids.length === 0) return false;
    return (await this.post('/v1/inbox/read', { installId: this.installId, ids: ids.slice(0, 100) }).catch(() => 0)) === 200;
  }

  /**
   * Tells FT.Engage which screens your app can open, so the console offers them as destinations for buttons, push
   * messages and links: `registerScreens([{ route: '/cards', name: 'Cards' }, { route: '/transfer/:id', name: 'Transfer' }])`.
   * `:name` parts are parameters. Sent once per start for the same list; fails quietly when offline. Resolves true when sent.
   */
  async registerScreens(screens: Array<{ route: string; name: string }>): Promise<boolean> {
    const clean = new Map<string, string>();
    for (const s of screens.slice(0, 300)) {
      const route = typeof s?.route === 'string' ? s.route.trim() : '';
      const name = typeof s?.name === 'string' ? s.name.trim().slice(0, 80) : '';
      if (/^\/[A-Za-z0-9/_:.-]{0,199}$/.test(route) && name) clean.set(route, name);
    }
    if (clean.size === 0) return false;
    const routes = [...clean].map(([route, name]) => ({ route, name })).sort((a, b) => (a.route < b.route ? -1 : 1));
    const signature = JSON.stringify(routes);
    if (signature === this.screensSent) return true;
    try {
      if ((await this.post('/v1/app/routes', { routes })) !== 200) return false;
    } catch {
      return false;
    }
    this.screensSent = signature;
    return true;
  }

  /** Removes inbox messages for this person, on every device. */
  async removeFromInbox(ids: string[]): Promise<boolean> {
    if (!this.consent || ids.length === 0) return false;
    return (await this.post('/v1/inbox/delete', { installId: this.installId, ids: ids.slice(0, 100) }).catch(() => 0)) === 200;
  }

  private async postJson(path: string, body: unknown): Promise<{ status: number; body: unknown }> {
    const url = `${this.config.endpoint.replace(/\/+$/, '')}${path}`;
    const headers: Record<string, string> = { 'content-type': 'application/json', authorization: `Bearer ${this.config.publicKey}`, [DEVICE_SECRET_HEADER]: this.deviceSecret };
    if (this.config.appId) headers['x-engage-app'] = this.config.appId;
    const res = await this.send(url, { method: 'POST', headers, body: JSON.stringify(body) });
    let parsed: unknown = null;
    if (res.status === 200 && res.text) {
      try {
        parsed = JSON.parse(await res.text());
      } catch {
        parsed = null;
      }
    }
    return { status: res.status, body: parsed };
  }

  private async post(path: string, body: unknown, read?: (reply: { showAmounts?: unknown }) => void) {
    const url = `${this.config.endpoint.replace(/\/+$/, '')}${path}`;
    const headers: Record<string, string> = { 'content-type': 'application/json', authorization: `Bearer ${this.config.publicKey}`, [DEVICE_SECRET_HEADER]: this.deviceSecret };
    if (this.config.appId) headers['x-engage-app'] = this.config.appId;
    const response = await this.send(url, { method: 'POST', headers, body: JSON.stringify(body) });
    if (read && response.status === 200 && response.text) {
      try {
        read(JSON.parse(await response.text()) as { showAmounts?: unknown });
      } catch {
        read({});
      }
    }
    return response.status;
  }

  /** Drops a refused identify so it cannot hold back everything queued after it. */
  private async refuseIdentity(refused: Record<string, unknown>, reason: string) {
    if (this.pendingIdentify !== refused) return;
    this.pendingIdentify = null;
    this.userId = null;
    await this.storage.remove('user');
    try {
      this.config.onIdentityRefused?.(reason);
    } catch {
      // An error in the app's handler must not stop the queue.
    }
  }

  private async sendIdentify(identify: Record<string, unknown>): Promise<boolean> {
    try {
      const url = `${this.config.endpoint.replace(/\/+$/, '')}/v1/identify`;
      const headers: Record<string, string> = { 'content-type': 'application/json', authorization: `Bearer ${this.config.publicKey}`, [DEVICE_SECRET_HEADER]: this.deviceSecret };
      if (this.config.appId) headers['x-engage-app'] = this.config.appId;
      const res = await this.send(url, { method: 'POST', headers, body: JSON.stringify(identify) });
      if (res.status === 401 && res.text) {
        const { error } = JSON.parse(await res.text()) as { error?: string };
        if (error?.startsWith('identity_')) {
          await this.refuseIdentity(identify, error);
          return true;
        }
      }
      if (res.status === 200 || res.status === 400) return true;
    } catch {
      this.fail();
      return false;
    }
    this.fail();
    return false;
  }

  private fail() {
    this.failures += 1;
    this.retryAt = this.now().getTime() + Math.min(300, 2 ** this.failures) * 1000;
  }

  flush(force = false): Promise<void> {
    const previous = this.flushing ?? Promise.resolve();
    const tail: Promise<void> = previous
      .then(() => this.run(force))
      .catch(() => undefined)
      .finally(() => {
        if (this.flushing === tail) this.flushing = null;
      });
    this.flushing = tail;
    return tail;
  }

  private async step(path: string, body: unknown, ok: number[]): Promise<boolean> {
    try {
      const status = await this.post(path, body);
      if (ok.includes(status)) return true;
    } catch {
      this.fail();
      return false;
    }
    this.fail();
    return false;
  }

  /** One flush through the Sync operation. Returns false when it stopped and the flush should wait for the retry. */
  private async runSync(): Promise<boolean> {
    for (let round = 0; round < 20; round += 1) {
      const consents = this.pendingConsents.slice(0, 20);
      const issues = this.pendingIssues.slice(0, 10);
      const batch = this.queue.slice(0, 50);
      if (!this.pendingRegister && !this.pendingLogout && !this.pendingIdentify && consents.length === 0 && issues.length === 0 && batch.length === 0) return true;
      const register = this.pendingRegister;
      const identify = this.pendingIdentify;
      const input: Record<string, unknown> = { installId: this.installId };
      if (register) input.register = register;
      if (this.pendingLogout) input.logout = true;
      if (identify) input.identify = identify;
      if (consents.length) input.consents = consents;
      if (issues.length) input.issues = issues;
      if (batch.length) input.events = { sentAt: this.now().toISOString(), events: batch };
      const url = `${this.config.endpoint.replace(/\/+$/, '')}/v1/graphql`;
      const headers: Record<string, string> = { 'content-type': 'application/json', authorization: `Bearer ${this.config.publicKey}`, [DEVICE_SECRET_HEADER]: this.deviceSecret };
      if (this.config.appId) headers['x-engage-app'] = this.config.appId;
      let outcome: SyncOutcome;
      try {
        const res = await this.send(url, { method: 'POST', headers, body: JSON.stringify({ id: SYNC_OPERATION, variables: { input } }) });
        outcome = readSync(res.status, res.text ? await res.text() : null);
      } catch {
        outcome = { kind: 'failed' };
      }
      if (outcome.kind === 'unsupported') {
        this.syncOff = true;
        return true;
      }
      if (outcome.kind === 'failed') {
        this.fail();
        return false;
      }
      const { done, stopped } = outcome;
      if (done.register && register) {
        await this.storage.set('registered', JSON.stringify(register));
        if (this.pendingRegister === register) this.pendingRegister = null;
      }
      if (done.logout) this.pendingLogout = false;
      const stoppedAtIdentify = stopped?.step === 'identify' && stopped.status === 401;
      const refused = done.identifyError ?? (stoppedAtIdentify ? 'identity_unverified' : null);
      if (refused && identify) await this.refuseIdentity(identify, refused);
      else if (done.identify && this.pendingIdentify === identify) this.pendingIdentify = null;
      if (done.consents > 0) {
        this.pendingConsents = this.pendingConsents.slice(done.consents);
        await this.storage.set('consents', JSON.stringify(this.pendingConsents));
      }
      if (done.issues > 0) {
        this.pendingIssues = this.pendingIssues.slice(done.issues);
        await this.storage.set('issues', JSON.stringify(this.pendingIssues));
      }
      if (done.events) {
        this.queue.splice(0, batch.length);
        await this.storage.set('queue', JSON.stringify(this.queue));
      }
      if (stopped && !stoppedAtIdentify) {
        this.fail();
        return false;
      }
    }
    return true;
  }

  private async run(force: boolean) {
    if (this.screenRules.wanted) void this.refreshScreenRules();
    if (!this.consent || (!force && this.now().getTime() < this.retryAt)) return;
    if (this.config.sync !== false && !this.syncOff) {
      if (!(await this.runSync())) return;
    }
    if (this.pendingRegister) {
      const register = this.pendingRegister;
      if (!(await this.step('/v1/register', register, [200, 400]))) return;
      await this.storage.set('registered', JSON.stringify(register));
      if (this.pendingRegister === register) this.pendingRegister = null;
    }
    if (this.pendingLogout) {
      if (!(await this.step('/v1/logout', { installId: this.installId }, [200, 400, 404]))) return;
      this.pendingLogout = false;
    }
    if (this.pendingIdentify) {
      const identify = this.pendingIdentify;
      if (!(await this.sendIdentify(identify))) return;
      if (this.pendingIdentify === identify) this.pendingIdentify = null;
    }
    while (this.recordingFrames) {
      const chunk = this.replay.take(this.installId, this.config.platform);
      if (!chunk) break;
      let status: number | null = null;
      try {
        status = await this.post('/v1/replay', chunk, (reply) => {
          this.amounts = reply.showAmounts === true;
        });
      } catch {
        status = null;
      }
      if (status === 403) {
        this.replayOff = true;
        this.uploader?.clear();
        break;
      }
      if (status === null || status >= 500 || status === 429) return;
    }
    await this.uploader?.pump();
    while (this.pendingConsents.length > 0) {
      if (!(await this.step('/v1/consent', this.pendingConsents[0], [200, 400, 404]))) return;
      this.pendingConsents = this.pendingConsents.slice(1);
      await this.storage.set('consents', JSON.stringify(this.pendingConsents));
    }
    while (this.pendingIssues.length > 0) {
      if (!(await this.step('/v1/issues', this.pendingIssues[0], [200, 201, 400, 404]))) return;
      this.pendingIssues = this.pendingIssues.slice(1);
      await this.storage.set('issues', JSON.stringify(this.pendingIssues));
    }
    while (this.queue.length > 0) {
      const batch = this.queue.slice(0, 50);
      if (!(await this.step('/v1/events', { sentAt: this.now().toISOString(), events: batch }, [200, 400, 422]))) return;
      this.queue.splice(0, batch.length);
      await this.storage.set('queue', JSON.stringify(this.queue));
    }
    this.failures = 0;
    this.retryAt = 0;
  }

  close() {
    if (this.timer) clearInterval(this.timer);
    this.timer = null;
  }
}
