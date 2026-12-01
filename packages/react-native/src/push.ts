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

/**
 * Connects React Native Firebase messaging to FT.Engage: reports permission and token (and every new
 * token), notifications received while the app is open, and the notification that opened the app.
 * Returns a function that stops listening.
 */
export const trackPush = async (engage: FtEngage, messaging: MessagingLike): Promise<() => void> => {
  const sync = async (token?: string) => {
    const status = statusOf(await messaging.hasPermission());
    await engage.setPush(status, status === 'granted' ? (token ?? (await messaging.getToken())) : undefined);
  };
  await sync();
  const stops = [
    messaging.onTokenRefresh((token) => void sync(token)),
    messaging.onMessage((m) => engage.pushReceived(m.data ?? {})),
    messaging.onNotificationOpenedApp((m) => engage.pushOpened(m.data ?? {})),
  ];
  const first = await messaging.getInitialNotification();
  if (first?.data) engage.pushOpened(first.data);
  return () => stops.forEach((stop) => stop());
};
