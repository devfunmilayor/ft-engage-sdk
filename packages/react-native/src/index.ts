import AsyncStorage from '@react-native-async-storage/async-storage';
import { Alert, AppState, Linking, NativeModules, Platform } from 'react-native';
import { bind } from './bind.ts';
import { trackPush as listenForPush } from './push.ts';
import { setActiveEngage } from './deep_link.ts';
import type { BoundEngage, RnConfig } from './bind.ts';

export { trackNavigation, currentRoute } from './bind.ts';
export { chatOf } from './push.ts';
export { useInbox } from './inbox.ts';
export { useDeepLink } from './deep_link.ts';
export { useSupportChat } from './support_chat.ts';
export { useChat } from './chat.ts';
export { chatController } from './chat_controller.ts';
export { EngageInApp } from './in_app_view.ts';
export { inAppController } from './in_app_controller.ts';
export { EngageSlot } from './slot.ts';
export type { EngageFonts } from './in_app_font.ts';
export type { EngageSlotProps } from './slot.ts';
export type { EngageNavigationTheme } from './in_app_theme.ts';
export type { EngageInsets } from './in_app_adaptive.ts';
export type { CustomInApp, InAppControllerOptions } from './in_app_controller.ts';
export { EngageSensitive } from './sensitive.ts';
export { takeFrame } from './frames.ts';
export { EngageMessenger } from './messenger/messenger.ts';
export type { EngageMessengerProps } from './messenger/messenger.ts';
export { EngageScreenShare } from './messenger/share.ts';
export type { Picked, Pickers } from './messenger/thread.ts';
export type { EngageInAppProps, InAppStyle } from './in_app_view.ts';
export type { MessagingLike } from './push.ts';
export type { RnConfig } from './bind.ts';
export * from '@ft-engage/sdk';

/**
 * Connects React Native Firebase messaging to FT.Engage. Permission and token are read again every time the app returns
 * to the front, so a permission granted later is reported without a restart. Returns a function that stops listening.
 */
export const trackPush: typeof listenForPush = (engage, messaging, options = {}) => listenForPush(engage, messaging, { appState: AppState, ...options });

declare const ErrorUtils: { getGlobalHandler(): (e: unknown, f?: boolean) => void; setGlobalHandler(fn: (e: unknown, f?: boolean) => void): void } | undefined;

/** Starts FT.Engage in a React Native app: offline queue in AsyncStorage, flush on background, crash and error reporting, and deep links with ad click ids. */
declare const require: (name: string) => unknown;

/** React Native has no secure random source of its own; sealing calls needs one, so load the standard polyfill if the app has none. */
const ensureRandom = (): void => {
  if ((globalThis as { crypto?: { getRandomValues?: unknown } }).crypto?.getRandomValues) return;
  try {
    require('react-native-get-random-values');
  } catch {
    return;
  }
};

export const initEngage = async (config: RnConfig): Promise<BoundEngage> => {
  ensureRandom();
  const bound = await bind(config, {
    os: Platform.OS,
    osVersion: Platform.Version,
    appState: AppState,
    linking: Linking,
    alert: Alert,
    ...(NativeModules.FtEngageCapture ? { capture: (level: string, budget: number, showAmounts?: boolean) => NativeModules.FtEngageCapture.capture(level, 360, budget, showAmounts === true) } : {}),
    ...(NativeModules.FtEngageCapture?.integrityChecks
      ? {
          integrity: {
            checks: (id: string | null) => NativeModules.FtEngageCapture.integrityChecks(id),
            token: (nonce: string, project: number) =>
              Platform.OS === 'android' ? NativeModules.FtEngageCapture.integrityToken(nonce, project) : NativeModules.FtEngageCapture.integrityToken(nonce),
            verified: () => NativeModules.FtEngageCapture.integrityVerified(),
          },
        }
      : {}),
    ...(NativeModules.FtEngageCapture?.appId ? { appId: () => NativeModules.FtEngageCapture.appId() } : {}),
    ...(NativeModules.FtEngageCapture?.installSource ? { installSource: () => NativeModules.FtEngageCapture.installSource() } : {}),
    asyncStorage: AsyncStorage,
    ...(typeof ErrorUtils !== 'undefined' && ErrorUtils ? { errorUtils: ErrorUtils } : {}),
  });
  setActiveEngage(bound.engage);
  return bound;
};
