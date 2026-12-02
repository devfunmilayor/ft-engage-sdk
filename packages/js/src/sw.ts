import { BUTTON_PARAM, PUSH_PARAM, pushSend, pushTarget } from './push.ts';

interface ClickEvent {
  notification: { data?: unknown; close(): void };
  action?: string;
  waitUntil(work: Promise<unknown>): void;
}

interface WorkerScope {
  addEventListener(type: 'notificationclick', listener: (event: ClickEvent) => void): void;
  clients: { openWindow(url: string): Promise<unknown> };
  location: { origin: string };
}

const dataOf = (raw: unknown): Record<string, unknown> | null => {
  if (!raw || typeof raw !== 'object') return null;
  const record = raw as Record<string, unknown>;
  const fcm = record.FCM_MSG as { data?: Record<string, unknown> } | undefined;
  return fcm?.data ?? record;
};

/**
 * In your service worker: opens the app when one of our notifications is tapped, adding `ft_push` to the
 * address so `autoTrack` reports the open. A tapped button opens its own link. Pass `url` to choose the page
 * (the site root by default).
 */
export const handlePushClicks = (scope: WorkerScope, options: { url?: string } = {}) => {
  scope.addEventListener('notificationclick', (event) => {
    const data = dataOf(event.notification.data);
    const send = pushSend(data);
    if (send === null) return;
    event.notification.close();
    const button = event.action || null;
    const link = pushTarget(data, button);
    const web = link && (link.startsWith('/') || link.startsWith(scope.location.origin)) ? link : null;
    const target = new URL(web ?? (typeof data?.url === 'string' ? data.url : (options.url ?? '/')), scope.location.origin);
    target.searchParams.set(PUSH_PARAM, send);
    if (button) target.searchParams.set(BUTTON_PARAM, button);
    event.waitUntil(scope.clients.openWindow(target.toString()));
  });
};
