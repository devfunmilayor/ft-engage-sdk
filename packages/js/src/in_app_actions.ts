export type EngageActionType = 'openScreen' | 'openUrl' | 'deepLink' | 'close' | 'pushPermission' | 'openChat' | 'track' | 'copy' | 'page';

/**
 * What a button, image area or link in an in-app message does. Your app gets `openScreen`, `openUrl`, `deepLink`,
 * `openChat` and `pushPermission` through `onAction`; the SDK handles `close`, `page`, `track` and `copy` itself.
 */
export interface EngageAction {
  type: EngageActionType;
  /** For `openScreen`: the screen as registered in the console, such as `/transfer/:id`. */
  route?: string;
  /** For `openScreen`: the values for the route's `:name` parts. */
  params?: Record<string, string>;
  url?: string;
  /** For `track`: the event to record. */
  event?: string;
  /** For `copy`: the text to copy. For `track`: an optional value. */
  value?: string;
  /** For `page`: the page to go to, counting from 0. */
  page?: number;
}

/** Return true when your app handled the action; otherwise the SDK does its default (open links, ask for push permission). */
export type ActionHandler = (action: EngageAction) => boolean | void | Promise<boolean | void>;

const NAME = /^[a-z][a-z0-9_.]{0,63}$/;
const ROUTE = /^\/[A-Za-z0-9/_:.-]{0,199}$/;
const DANGEROUS = /^(javascript|data|vbscript|file|blob|about):/i;
const TYPES: EngageActionType[] = ['openScreen', 'openUrl', 'deepLink', 'close', 'pushPermission', 'openChat', 'track', 'copy', 'page'];

/** A link that is safe to open: never script or data links; for web links only http, https or a path on this site. */
export const safeUrl = (url: unknown, web = false): string | null => {
  if (typeof url !== 'string' || url.length === 0 || url.length > 1024) return null;
  const bare = url.replace(/[\u0000- ]/g, '');
  if (DANGEROUS.test(bare)) return null;
  try {
    const u = new URL(url, 'https://placeholder.invalid');
    if (DANGEROUS.test(u.protocol)) return null;
    if (web && u.protocol !== 'https:' && u.protocol !== 'http:') return null;
    return url;
  } catch {
    return null;
  }
};

/** Fills a route's `:name` parts, so `/transfer/:id` with `{ id: '7' }` becomes `/transfer/7`. Null when a part has no value. */
export const fillRoute = (route: string, params: Record<string, string> = {}): string | null => {
  let missing = false;
  const path = route.replace(/:([A-Za-z][A-Za-z0-9_]{0,39})/g, (_w, name: string) => {
    const v = params[name];
    if (v === undefined) missing = true;
    return encodeURIComponent(v ?? '');
  });
  return missing ? null : path;
};

/** Reads one action from a message, or null when it is not well formed or not safe. */
export const parseAction = (raw: unknown): EngageAction | null => {
  if (!raw || typeof raw !== 'object') return null;
  const j = raw as Record<string, unknown>;
  const type = j.type as EngageActionType;
  if (!TYPES.includes(type)) return null;
  const str = (v: unknown, max: number) => (typeof v === 'string' && v.length > 0 && v.length <= max ? v : undefined);
  switch (type) {
    case 'openScreen': {
      const route = str(j.route, 200);
      if (!route || !ROUTE.test(route)) return null;
      const params: Record<string, string> = {};
      if (j.params && typeof j.params === 'object') {
        for (const [k, v] of Object.entries(j.params as Record<string, unknown>).slice(0, 10)) if (typeof v === 'string' && v.length <= 200) params[k] = v;
      }
      return { type, route, ...(Object.keys(params).length ? { params } : {}) };
    }
    case 'openUrl':
    case 'deepLink': {
      const url = safeUrl(j.url, type === 'openUrl');
      return url ? { type, url } : null;
    }
    case 'track': {
      const event = str(j.event, 64);
      if (!event || !NAME.test(event)) return null;
      const value = str(j.value, 200);
      return { type, event, ...(value ? { value } : {}) };
    }
    case 'copy': {
      const value = str(j.value, 200);
      return value ? { type, value } : null;
    }
    case 'page':
      return typeof j.page === 'number' && Number.isInteger(j.page) && j.page >= 0 && j.page <= 4 ? { type, page: j.page } : null;
    default:
      return { type };
  }
};

/** What the platform layer does for the actions the SDK handles or falls back on. */
export interface ActionEnv {
  onAction?: ActionHandler | undefined;
  close(): void;
  page(n: number): void;
  track(event: string, value?: string): void;
  copy(value: string): void | Promise<unknown>;
  pushPermission?(): void | Promise<unknown>;
  openUrl(url: string): void;
  deepLink(url: string): void;
}

/** Whether a button with these actions counts as a tap: closing and turning pages do not. */
export const countsAsTap = (actions: EngageAction[]): boolean => actions.some((a) => a.type !== 'close' && a.type !== 'page');

/** Runs actions one after another, in order. A handler that throws or returns false leaves the action to the SDK's default. */
export const runActions = async (actions: EngageAction[], env: ActionEnv): Promise<void> => {
  for (const a of actions) {
    if (a.type === 'close') env.close();
    else if (a.type === 'page') env.page(a.page ?? 0);
    else if (a.type === 'track') {
      if (a.event) env.track(a.event, a.value);
    } else if (a.type === 'copy') {
      if (a.value) await Promise.resolve(env.copy(a.value)).catch(() => undefined);
    } else {
      let handled = false;
      if (env.onAction) {
        try {
          handled = (await env.onAction(a)) === true;
        } catch {
          handled = false;
        }
      }
      if (handled) continue;
      if (a.type === 'openUrl' && a.url && safeUrl(a.url, true)) env.openUrl(a.url);
      else if (a.type === 'deepLink' && a.url && safeUrl(a.url)) env.deepLink(a.url);
      else if (a.type === 'pushPermission') await Promise.resolve(env.pushPermission?.()).catch(() => undefined);
    }
  }
};
