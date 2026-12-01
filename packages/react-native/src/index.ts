import AsyncStorage from '@react-native-async-storage/async-storage';
import { AppState, Linking, Platform } from 'react-native';
import { bind } from './bind.ts';
import type { BoundEngage, RnConfig } from './bind.ts';

export { trackNavigation, currentRoute } from './bind.ts';
export { trackPush } from './push.ts';
export type { MessagingLike } from './push.ts';
export type { RnConfig } from './bind.ts';
export * from '@ft-engage/sdk';

declare const ErrorUtils: { getGlobalHandler(): (e: unknown, f?: boolean) => void; setGlobalHandler(fn: (e: unknown, f?: boolean) => void): void } | undefined;

/** Starts FT.Engage in a React Native app: offline queue in AsyncStorage, flush on background, crash and error reporting, and deep links with ad click ids. */
export const initEngage = (config: RnConfig): Promise<BoundEngage> =>
  bind(config, {
    os: Platform.OS,
    appState: AppState,
    linking: Linking,
    asyncStorage: AsyncStorage,
    ...(typeof ErrorUtils !== 'undefined' && ErrorUtils ? { errorUtils: ErrorUtils } : {}),
  });
