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

/** The support chat a notification is about, or null when it is not a chat reply. */
export const chatOf = (data: Record<string, unknown> | undefined): string | null => {
  const id = data?.conversationId;
  return data?.ftengage_type === 'chat' && typeof id === 'string' && /^[0-9a-fA-F-]{36}$/.test(id) ? id : null;
};

/**
 * Connects React Native Firebase messaging to FT.Engage: reports permission and token (and every new
 * token), notifications received while the app is open, and the notification that opened the app.
 * `onLink` gets the campaign's deep link when a tapped notification has one; `onChat` gets the chat id when the person
 * taps a support chat reply, so the app can open its chat screen. Returns a function that stops listening.
 */
export const trackPush = async (
  engage: FtEngage,
  messaging: MessagingLike,
  options: { onLink?: (link: string) => void; onChat?: (conversationId: string) => void } = {},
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
  const sync = async (token?: string) => {
    const status = statusOf(await messaging.hasPermission());
    await engage.setPush(status, status === 'granted' ? (token ?? (await messaging.getToken())) : undefined);
  };
  await sync();
  const stops = [
    messaging.onTokenRefresh((token) => void sync(token)),
    messaging.onMessage((m) => engage.pushReceived(m.data ?? {})),
    messaging.onNotificationOpenedApp((m) => opened(m.data ?? {})),
  ];
  const first = await messaging.getInitialNotification();
  if (first?.data) opened(first.data);
  return () => stops.forEach((stop) => stop());
};
