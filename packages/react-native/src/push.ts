import type { FtEngage } from '@ft-engage/sdk';

type Data = Record<string, unknown> | undefined;
type Message = { data?: Data } | null;
type Unsubscribe = () => void;

/** The parts of `@react-native-firebase/messaging` that FT.Engage uses, so the SDK does not depend on it. */
export interface MessagingLike {
  hasPermission(): Promise<number>;
  getToken(): Promise<string>;
  onTokenRefresh(listener: (token: string) => void): Unsubscribe;
  onMessage(listener: (message: { data?: Data }) => void): Unsubscribe;
  onNotificationOpenedApp(listener: (message: { data?: Data }) => void): Unsubscribe;
  getInitialNotification(): Promise<Message>;
}

const statusOf = (permission: number): 'granted' | 'denied' | 'unknown' =>
  permission === 1 || permission === 2 ? 'granted' : permission === 0 ? 'denied' : 'unknown';

type AppStateLike = { addEventListener(type: 'change', fn: (state: string) => void): { remove(): void } };

const resyncs = new Set<() => unknown>();

/** Reads permission and token again for every running `trackPush`, for example after the person answers a prompt. */
export const resyncPush = (): void => resyncs.forEach((sync) => sync());

/** The support chat a notification is about, or null when it is not a chat reply. */
export const chatOf = (data: Record<string, unknown> | undefined): string | null => {
  const id = data?.conversationId;
  return data?.ftengage_type === 'chat' && typeof id === 'string' && /^[0-9a-fA-F-]{36}$/.test(id) ? id : null;
};

/**
 * Connects React Native Firebase messaging to FT.Engage: reports permission and token (again when the app returns to
 * the front, and on every new token), notifications received while the app is open, and the notification that opened the app.
 * `onLink` gets the campaign's deep link when a tapped notification has one; `onChat` gets the chat id when the person
 * taps a support chat reply, so the app can open its chat screen. Returns a function that stops listening.
 */
export const trackPush = async (
  engage: FtEngage,
  messaging: MessagingLike,
  options: { onLink?: (link: string) => void; onChat?: (conversationId: string) => void; appState?: AppStateLike } = {},
): Promise<() => void> => {
  const opened = (data: Record<string, unknown>) => {
    const chat = chatOf(data);
    if (chat) {
      engage.pushOpened(data);
      options.onChat?.(chat);
      return;
    }
    const link = engage.pushOpened(data);
    if (link && options.onLink) options.onLink(link);
  };
  const read = async (token?: string) => {
    const status = statusOf(await messaging.hasPermission());
    // The token can be unavailable for a moment (iOS before the APNs token); the next sync tries again.
    const current = status === 'granted' ? (token ?? (await messaging.getToken().catch(() => undefined))) : undefined;
    await engage.setPush(status, current);
  };
  let last: Promise<unknown> = Promise.resolve();
  // One at a time, so an older answer never lands after a newer one.
  const sync = (token?: string) => (last = last.then(() => read(token)).catch(() => undefined));
  await sync();
  const stops = [
    messaging.onTokenRefresh((token) => void sync(token)),
    messaging.onMessage((m) => engage.pushReceived(m.data ?? {})),
    messaging.onNotificationOpenedApp((m) => opened(m.data ?? {})),
  ];
  const resync = () => sync();
  resyncs.add(resync);
  stops.push(() => resyncs.delete(resync));
  const state = options.appState?.addEventListener('change', (s) => {
    if (s === 'active') void sync();
  });
  if (state) stops.push(() => state.remove());
  const first = await messaging.getInitialNotification();
  if (first?.data) opened(first.data);
  return () => stops.forEach((stop) => void stop());
};
