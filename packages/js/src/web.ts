import type { FtEngage } from './client.ts';
import { BUTTON_PARAM, PUSH_PARAM } from './push.ts';
import { mountInApp } from './in_app_view.ts';
import type { MountInAppOptions } from './in_app_view.ts';
import { snapshotDom } from './dom_frame.ts';
import { frameDefaults } from './frames.ts';
import { secureZone } from './secure_zone.ts';
import type { FrameReason } from './frames.ts';
export { buildCard, mountInApp, mountSlot } from './in_app_view.ts';
export { mountChatWidget, startChatWidget } from './chat_widget/widget.ts';
export type { WidgetOptions } from './chat_widget/widget.ts';
export { mountMessenger, startMessenger } from './messenger/widget.ts';
export type { MessengerOptions } from './messenger/widget.ts';
export type { HelpArticle, HelpSource } from './messenger/types.ts';
export { consentChoices, mountConsentBanner } from './consent_banner.ts';
export type { BannerPurpose, ConsentBannerOptions } from './consent_banner.ts';
export type { CustomInApp, InAppStyle, MountInAppOptions, MountSlotOptions } from './in_app_view.ts';
export type { EngageDesign, EngageDesignColors } from './adapt/theme.ts';
export type { ActionHandler, EngageAction } from './in_app_actions.ts';
import type { ScreenContent, ScreenError, ScreenField } from './digest.ts';

export interface AutoTrackOptions {
  screens?: boolean;
  taps?: boolean;
  errors?: boolean;
  content?: boolean;
  contentIntervalMs?: number;
  screenName?: (location: Location) => string;
  /** Draw in-app messages on the page. On by default. */
  inApp?: boolean;
  /** How in-app messages behave: `onAction` for buttons that open screens, `onCustom` for custom designs, `style`. */
  inAppOptions?: Omit<MountInAppOptions, 'document'>;
}

const SENSITIVE = '[data-engage-sensitive]';
/** Table cells, list rows, paragraphs and the like hold customers' data more often than the app's own words. */
const CUSTOMER_DATA = 'table,li,dd,p,blockquote,figure,[role=row],[role=listitem],[role=cell],[role=gridcell]';
const INTERACTIVE = 'a,button,input,select,textarea,label,summary,[role=button],[role=link],[role=tab],[role=menuitem],[onclick],[tabindex]';
const DATA_ROW = 'td,li,dd,[role=row],[role=listitem],[role=cell],[role=gridcell],[role=option]';
const NAVIGATION = 'nav,[role=navigation],[role=menu],[role=menubar],[role=tablist],[role=toolbar]';
/** What the person typed or picked, never read as words. */
const TYPED = 'input,select,option,textarea,[contenteditable]:not([contenteditable=false])';
const UNREAD = `${SENSITIVE},${TYPED},script,style,[hidden],[aria-hidden=true]`;

const visible = (el: Element): boolean => {
  if (el.closest(SENSITIVE)) return false;
  const html = el as HTMLElement;
  if (html.hidden || html.closest('[hidden],[aria-hidden=true]')) return false;
  const rect = html.getBoundingClientRect?.();
  return !rect || (rect.width > 0 && rect.height > 0);
};

const wordsIn = (node: Node): string => {
  if (node.nodeType === 3) return node.textContent ?? '';
  if (node.nodeType !== 1 || (node as Element).matches(UNREAD)) return '';
  return Array.from(node.childNodes, wordsIn).join('');
};

const text = (el: Element | null | undefined) =>
  !el || el.closest(`${SENSITIVE},${TYPED}`) ? '' : wordsIn(el).replace(/\s+/g, ' ').trim();

/** A control that stands for a customer's record, so its words are left on the page. */
const ofCustomer = (el: Element): boolean =>
  el.querySelector(CUSTOMER_DATA) !== null ||
  (el.closest(DATA_ROW) !== null && el.closest(NAVIGATION) === null) ||
  (el.matches('a:not([role=button])') && el.closest('p,blockquote,figure') !== null);

const labelOf = (el: Element): string =>
  el.getAttribute('aria-label') ?? (el as HTMLInputElement).placeholder ?? text(el.closest('label')) ?? '';

/** The browser's own message can quote what was typed, so only the app's message is read once a field is filled. */
const invalidMessage = (el: HTMLInputElement): string =>
  (el.value && !el.validity?.customError ? '' : el.validationMessage) || 'Invalid';

const fieldLabel = (el: HTMLInputElement): string => {
  const id = el.id;
  const linked = id ? el.ownerDocument.querySelector(`label[for="${CSS.escape(id)}"]`) : null;
  return el.getAttribute('aria-label') || text(linked) || text(el.closest('label')) || el.placeholder || el.name || 'Field';
};

/** The path as a screen name, without the email addresses, account and phone numbers some paths carry. */
export const pathScreen = (pathname: string): string =>
  pathname
    .split('/')
    .map((part) => (/@|%40|\d{7,}/i.test(part) ? ':id' : part))
    .join('/') || '/';

export const readPage = (doc: Document = document): ScreenContent => {
  const all = (selector: string) => Array.from(doc.querySelectorAll(selector)).filter(visible);
  const fields: ScreenField[] = [];
  const errors: ScreenError[] = [];
  for (const el of all('input:not([type=hidden]):not([type=submit]):not([type=button]),select,textarea') as HTMLInputElement[]) {
    const label = fieldLabel(el);
    const described = el.getAttribute('aria-describedby');
    const hint = described ? text(doc.getElementById(described)) : '';
    const invalid = el.getAttribute('aria-invalid') === 'true';
    const error = invalid ? hint || invalidMessage(el) : null;
    const filled = el.type === 'checkbox' || el.type === 'radio' ? el.checked : el.value !== '';
    fields.push({ label, filled, error });
    if (error) errors.push({ where: 'field', message: error, field: label });
  }
  for (const el of all('[role=alert],[aria-live=assertive],.error,.error-message,.alert-danger,.toast-error')) {
    const message = text(el);
    if (message) errors.push({ where: el.closest('[role=dialog]') ? 'dialog' : 'banner', message });
  }
  const dialog = all('[role=dialog],dialog[open]')[0];
  return {
    title: text(all('h1')[0]) || doc.title || null,
    texts: all('h2,h3,dt').filter((el) => !el.closest(CUSTOMER_DATA)).map(text).filter(Boolean),
    buttons: all('button,[role=button],a[href],input[type=submit],input[type=button]')
      .filter((b) => !ofCustomer(b))
      .map((b) => text(b) || labelOf(b))
      .filter(Boolean),
    fields,
    errors,
    images: all('img,svg[role=img]').length,
    listItems: all('li,[role=listitem],[role=row]').length,
    dialog: dialog ? text(dialog.querySelector('h1,h2,h3,[role=heading]')) || null : null,
  };
};

export const autoTrack = (engage: FtEngage, options: AutoTrackOptions = {}): (() => void) => {
  void engage.refreshScreenRules();
  const w = globalThis.window;
  if (!w) return () => undefined;
  const stops: Array<() => void> = [];
  const name = options.screenName ?? ((l: Location) => pathScreen(l.pathname));
  const frame = (why: FrameReason, error?: string, delayMs = 0) => {
    const frames = engage.config.frames;
    if (!frames || !engage.recordingFrames) return;
    setTimeout(() => {
      if (engage.entering) return;
      const shot = snapshotDom(w.document, frameDefaults(frames).level, frameDefaults(frames).maskBudgetMs, engage.showAmounts);
      if (shot) void engage.frameTaken(shot, why, error);
    }, delayMs);
  };
  const onRoute = () => {
    engage.screen(name(w.location));
    frame('screen', undefined, 350);
  };
  if (options.screens !== false) {
    onRoute();
    for (const method of ['pushState', 'replaceState'] as const) {
      const original = w.history[method].bind(w.history);
      w.history[method] = (...args: Parameters<History['pushState']>) => {
        original(...args);
        onRoute();
      };
      stops.push(() => (w.history[method] = original));
    }
    w.addEventListener('popstate', onRoute);
    w.addEventListener('hashchange', onRoute);
    stops.push(() => w.removeEventListener('popstate', onRoute), () => w.removeEventListener('hashchange', onRoute));
  }
  if (options.taps !== false) {
    const onClick = (e: MouseEvent) => {
      const target = e.target instanceof Element ? e.target : null;
      if (!target) return;
      const hit = target.closest(INTERACTIVE);
      const label = hit && !ofCustomer(hit) ? text(hit).slice(0, 40) || labelOf(hit) : null;
      const zone = secureZone(target, label, w);
      if (zone) {
        engage.zoneTap(zone);
        return;
      }
      engage.touched({ k: 'tap', x: Math.max(0, Math.round(e.clientX)), y: Math.max(0, Math.round(e.clientY)), ...(hit ? {} : { dead: true as const }) });
      frame('change', undefined, 300);
      engage.tap({ x: e.clientX / Math.max(1, w.innerWidth), y: e.clientY / Math.max(1, w.innerHeight), label, dead: !hit, vw: w.innerWidth, vh: w.innerHeight });
    };
    w.document.addEventListener('click', onClick, true);
    stops.push(() => w.document.removeEventListener('click', onClick, true));
  }
  let settling: ReturnType<typeof setTimeout> | undefined;
  const onScroll = () => {
    settling ??= setTimeout(() => {
      settling = undefined;
      frame('change');
    }, 500);
  };
  w.document.addEventListener('scroll', onScroll, true);
  stops.push(() => w.document.removeEventListener('scroll', onScroll, true));
  if (options.errors !== false) {
    const onError = (e: ErrorEvent) => engage.error(e.error ?? e.message, { source: 'window' });
    const onRejection = (e: PromiseRejectionEvent) => engage.error(e.reason, { source: 'promise' });
    w.addEventListener('error', onError);
    w.addEventListener('unhandledrejection', onRejection);
    stops.push(() => w.removeEventListener('error', onError), () => w.removeEventListener('unhandledrejection', onRejection));
  }
  if (options.content !== false) {
    const timer = setInterval(() => {
      try {
        const change = engage.content(readPage(w.document));
        if (change.kind === 'error') frame('error', change.message);
        else if (change.kind === 'changed') frame('change');
      } catch {
        return;
      }
    }, options.contentIntervalMs ?? 1500);
    stops.push(() => clearInterval(timer));
  }
  const onHide = () => {
    engage.mark(w.document.visibilityState === 'hidden' ? 'bg' : 'fg');
    if (w.document.visibilityState === 'hidden') void engage.flush(true);
    else {
      engage.track('app.opened');
      void engage.inApp?.refresh().catch(() => undefined);
    }
  };
  w.document.addEventListener('visibilitychange', onHide);
  stops.push(() => w.document.removeEventListener('visibilitychange', onHide));
  if (options.inApp !== false) stops.push(mountInApp(engage, { ...options.inAppOptions, document: w.document }));
  void engage.openedFrom(w.location.href);
  if (engage.config.linkDomains?.includes(w.location.host)) void engage.handleLink(w.location.href);
  const params = new URL(w.location.href).searchParams;
  const pushed = params.get(PUSH_PARAM);
  if (pushed) engage.pushOpened({ stepId: pushed }, params.get(BUTTON_PARAM));
  return () => stops.forEach((stop) => stop());
};
