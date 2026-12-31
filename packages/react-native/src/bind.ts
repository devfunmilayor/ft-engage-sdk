import { FtEngage } from '@ft-engage/sdk';
import type { EngageConfig, IntegrityCheck, IntegrityToken, KeyValueStorage } from '@ft-engage/sdk';
import { takeFrame, useFrameCapture } from './frames.ts';
import type { FrameCapture } from './frames.ts';

export interface NativeDeps {
  os: string;
  appState: { addEventListener(type: 'change', fn: (state: string) => void): { remove(): void } };
  linking: { getInitialURL(): Promise<string | null>; addEventListener(type: 'url', fn: (e: { url: string }) => void): { remove(): void } };
  errorUtils?: {
    getGlobalHandler(): (error: unknown, isFatal?: boolean) => void;
    setGlobalHandler(fn: (error: unknown, isFatal?: boolean) => void): void;
  };
  alert?: { alert: (title: string, message?: string, ...rest: unknown[]) => void };
  capture?: FrameCapture;
  integrity?: {
    checks(id: string | null): Promise<string[]>;
    token(nonce: string, cloudProjectNumber: number): Promise<IntegrityToken | null>;
    verified(): Promise<void>;
  };
  installSource?: () => Promise<{ referrer?: string | null; appleToken?: string | null } | null>;
  /** The app's package name (Android) or bundle id (iOS), so every install says which app it belongs to. */
  appId?: () => Promise<string | null>;
  /** The OS version, such as `17.2` or `17.2.1`, for the probable match on an iPhone first open. */
  osVersion?: string | number;
  asyncStorage: { getItem(k: string): Promise<string | null>; setItem(k: string, v: string): Promise<void>; removeItem(k: string): Promise<void> };
}

export type RnConfig = Omit<EngageConfig, 'platform' | 'storage' | 'integrity'> & {
  errors?: boolean;
  links?: boolean;
  alerts?: boolean;
  /** App integrity with the native checks, App Attest on iOS and Play Integrity on Android when set up. */
  integrity?: boolean;
  /** Android: SHA-256 of your release signing certificate. iOS: your bundle id. Used to detect a repackaged app. */
  appIdentity?: string;
  /** Android: your Google Cloud project number, for Play Integrity when your app adds `com.google.android.play:integrity`. */
  playCloudProjectNumber?: number;
  /** Reads the Play install referrer or the Apple Search Ads token once, so installs count toward the right campaign. On by default. */
  installSource?: boolean;
  /** The screens your app can open, such as `[{ route: '/cards', name: 'Cards' }, { route: '/transfer/:id', name: 'Transfer' }]`, so the console offers them as destinations for buttons and links. */
  screens?: Array<{ route: string; name: string }>;
  /**
   * Report every `https` link that opens the app (universal links and app links) with `Linking.getInitialURL()` and
   * the `url` event, and deliver where it leads to `onDeepLink` and `useDeepLink`. Off until set; without it, call
   * `engage.handleLink(url)` yourself.
   */
  autoLinks?: boolean;
};

/** `17.2` from `17.2.1`, `17` from `17`, or null. */
export const parseOsVersion = (raw: string | number | undefined): string | null => {
  const found = /^(\d+)(?:\.(\d+))?/.exec(String(raw ?? '').trim());
  if (!found) return null;
  return found[2] === undefined ? found[1]! : `${found[1]}.${found[2]}`;
};

const ERRORISH = /error|fail|wrong|invalid|incorrect|unable|could ?n[o']t|can ?n[o']t|try again|declined|insufficient|expired|denied|blocked|locked|went wrong|not found|timed? ?out|no internet|offline/i;

export const asyncStorageAdapter = (s: NativeDeps['asyncStorage'], prefix = 'ft_engage.'): KeyValueStorage => ({
  get: (k) => s.getItem(prefix + k),
  set: (k, v) => s.setItem(prefix + k, v),
  remove: (k) => s.removeItem(prefix + k),
});

export interface BoundEngage {
  engage: FtEngage;
  stop(): void;
}

/** React Native's own flag for a development build. */
declare const __DEV__: boolean | undefined;

export const bind = async (config: RnConfig, deps: NativeDeps): Promise<BoundEngage> => {
  const platform = deps.os === 'ios' ? 'ios' : deps.os === 'android' ? 'android' : 'web';
  const native = deps.integrity;
  let lastKind: string | null = null;
  const integrity =
    config.integrity && native
      ? {
          auto: false,
          checks: () => native.checks(config.appIdentity ?? null) as Promise<IntegrityCheck[]>,
          token: async (nonce: string) => {
            const token = await native.token(nonce, config.playCloudProjectNumber ?? 0);
            lastKind = token?.kind ?? null;
            return token;
          },
        }
      : config.integrity === true;
  const appId = config.appId ?? (await deps.appId?.().catch(() => null)) ?? undefined;
  const build = config.build ?? (typeof __DEV__ !== 'undefined' && __DEV__ ? 'debug' : 'release');
  const engage = await FtEngage.init({ sdk: 'react-native', build, ...config, ...(appId ? { appId } : {}), integrity, platform, storage: asyncStorageAdapter(deps.asyncStorage) });
  if (config.integrity && native) {
    void engage
      .checkIntegrity()
      .then((r) => (r?.verified && lastKind === 'app_attest' ? native.verified() : undefined))
      .catch(() => undefined);
  }
  if (config.installSource !== false && platform !== 'web' && (deps.installSource || platform === 'ios')) {
    const osVersion = parseOsVersion(deps.osVersion);
    void (deps.installSource ? deps.installSource() : Promise.resolve(null))
      .then((found) => {
        const probable = platform === 'ios' && config.probableMatching !== false;
        const source = { ...(found ?? {}), ...(probable ? { probable: true, ...(osVersion ? { osVersion } : {}) } : {}) };
        return found || probable ? engage.reportInstallSource(source) : undefined;
      })
      .catch(() => undefined);
  }
  if (config.screens?.length) void engage.registerScreens(config.screens).catch(() => undefined);
  void engage.refreshScreenRules();
  const stops: Array<() => void> = [];
  useFrameCapture(deps.capture ?? null);
  let appState = 'active';
  const sub = deps.appState.addEventListener('change', (state) => {
    const wasAway = appState !== 'active';
    appState = state;
    if (state === 'active') {
      engage.mark('fg');
      if (wasAway) {
        engage.track('app.opened');
        void engage.inApp?.refresh().catch(() => undefined);
      }
    }
    if (state === 'background' || state === 'inactive') {
      engage.mark('bg');
      void engage.flush(true);
    }
  });
  stops.push(() => sub.remove());
  if (config.errors !== false && deps.errorUtils) {
    const eu = deps.errorUtils;
    const previous = eu.getGlobalHandler();
    eu.setGlobalHandler((error, isFatal) => {
      engage.error(error, { fatal: isFatal === true, source: 'react-native' });
      if (isFatal) void engage.flush(true);
      previous(error, isFatal);
    });
    stops.push(() => eu.setGlobalHandler(previous));
  }
  if (config.alerts !== false && deps.alert) {
    const holder = deps.alert;
    const original = holder.alert;
    holder.alert = (title: string, message?: string, ...rest: unknown[]) => {
      try {
        const text = [title, message].filter((t): t is string => typeof t === 'string' && t.trim() !== '').join(': ');
        if (text) {
          const change = engage.content({ dialog: title, errors: ERRORISH.test(text) ? [{ where: 'dialog', message: text }] : [] });
          if (change.kind === 'error') void takeFrame(engage, 'error', change.message, 120);
        }
      } catch {
        // never let reporting break the app's alert
      }
      original.call(holder, title, message, ...rest);
    };
    stops.push(() => (holder.alert = original));
  }
  if (config.links !== false || config.autoLinks === true) {
    const first = await deps.linking.getInitialURL().catch(() => null);
    if (first) {
      if (config.links !== false) await engage.openedFrom(first);
      if (config.autoLinks === true) void engage.handleLink(first).catch(() => undefined);
    }
    const link = deps.linking.addEventListener('url', (e) => {
      if (config.links !== false) void engage.openedFrom(e.url);
      if (config.autoLinks === true) void engage.handleLink(e.url).catch(() => undefined);
    });
    stops.push(() => link.remove());
  }
  return { engage, stop: () => stops.forEach((s) => s()) };
};

type NavState = { index?: number; routes: Array<{ name: string; state?: NavState }> } | undefined;

export const currentRoute = (state: NavState): string | null => {
  let s = state;
  let name: string | null = null;
  while (s && s.routes.length > 0) {
    const route = s.routes[s.index ?? s.routes.length - 1]!;
    name = route.name;
    s = route.state;
  }
  return name;
};

/** Call from React Navigation's `onReady` and `onStateChange`: `onStateChange={() => trackNavigation(engage, ref.getRootState())}`. */
export const trackNavigation = (engage: FtEngage, state: NavState) => {
  const name = currentRoute(state);
  if (!name) return;
  const before = engage.pending;
  engage.screen(name);
  if (engage.pending !== before) void takeFrame(engage, 'screen', undefined, 350);
};
