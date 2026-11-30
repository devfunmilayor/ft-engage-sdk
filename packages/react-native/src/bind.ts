import { FtEngage } from '@ft-engage/sdk';
import type { EngageConfig, KeyValueStorage } from '@ft-engage/sdk';

export interface NativeDeps {
  os: string;
  appState: { addEventListener(type: 'change', fn: (state: string) => void): { remove(): void } };
  linking: { getInitialURL(): Promise<string | null>; addEventListener(type: 'url', fn: (e: { url: string }) => void): { remove(): void } };
  errorUtils?: {
    getGlobalHandler(): (error: unknown, isFatal?: boolean) => void;
    setGlobalHandler(fn: (error: unknown, isFatal?: boolean) => void): void;
  };
  asyncStorage: { getItem(k: string): Promise<string | null>; setItem(k: string, v: string): Promise<void>; removeItem(k: string): Promise<void> };
}

export type RnConfig = Omit<EngageConfig, 'platform' | 'storage'> & { errors?: boolean; links?: boolean };

export const asyncStorageAdapter = (s: NativeDeps['asyncStorage'], prefix = 'ft_engage.'): KeyValueStorage => ({
  get: (k) => s.getItem(prefix + k),
  set: (k, v) => s.setItem(prefix + k, v),
  remove: (k) => s.removeItem(prefix + k),
});

export interface BoundEngage {
  engage: FtEngage;
  stop(): void;
}

export const bind = async (config: RnConfig, deps: NativeDeps): Promise<BoundEngage> => {
  const platform = deps.os === 'ios' ? 'ios' : deps.os === 'android' ? 'android' : 'web';
  const engage = await FtEngage.init({ ...config, platform, storage: asyncStorageAdapter(deps.asyncStorage) });
  const stops: Array<() => void> = [];
  const sub = deps.appState.addEventListener('change', (state) => {
    if (state === 'background' || state === 'inactive') void engage.flush(true);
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
  if (config.links !== false) {
    const first = await deps.linking.getInitialURL().catch(() => null);
    if (first) await engage.openedFrom(first);
    const link = deps.linking.addEventListener('url', (e) => void engage.openedFrom(e.url));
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
  if (name) engage.screen(name);
};
