import type { InAppSize } from '@ft-engage/sdk';
import { countsAsTap, runActions, safeUrl } from '@ft-engage/sdk';
import type { ActionEnv, ActionHandler, EngageAction, FtEngage, InAppMessage } from '@ft-engage/sdk';
import { resyncPush } from './push.ts';

export interface InAppControllerOptions {
  /** Called for `openScreen`, `openUrl`, `deepLink`, `openChat` and `pushPermission`. Return true when your app handled it. */
  onAction?: ActionHandler;
  /** React Native has no clipboard of its own: pass one, for example `Clipboard.setString` from `@react-native-clipboard/clipboard`. */
  onCopy?: (text: string) => void | Promise<unknown>;
  /** Asks for notification permission when a button has the `pushPermission` action. */
  onRequestPush?: () => void | Promise<unknown>;
}

/** What a custom design (`layout: 'custom'`) gets, so your app can draw it and still report what the person did. */
export interface CustomInApp {
  id: string;
  /** The payload you set in the console. */
  custom: Record<string, unknown>;
  /** The size set in the console, for your own drawing to follow. */
  size?: InAppSize;
  /** The person tapped something; `button` says what, for reports. */
  tap(button?: string): void;
  /** The message is done: it reports a dismissal, or nothing more if a tap was already reported. */
  close(): void;
}

/** What the view gives the controller for the message on screen. */
export interface InAppUi {
  page(n: number): void;
}

/**
 * The state behind `<EngageInApp/>`: which message is up, what the person tapped, and which actions run. Taps are
 * reported once per message; a button that only closes or turns a page is not a tap.
 */
export const inAppController = (engage: FtEngage, open: (url: string) => void, options: InAppControllerOptions = {}) => {
  const engine = engage.inApp;
  const tapped = new Set<string>();
  let current: ((m: InAppMessage | null) => void) | null = null;

  const env = (m: InAppMessage, ui: InAppUi, close: () => void): ActionEnv => ({
    onAction: options.onAction,
    close,
    page: (n) => ui.page(n),
    track: (event, value) => engage.track(event, { message: m.id, ...(value ? { value } : {}) }),
    copy: async (text) => {
      if (options.onCopy) await options.onCopy(text);
      else await options.onAction?.({ type: 'copy', value: text });
    },
    ...(options.onRequestPush
      ? {
          pushPermission: async () => {
            try {
              await options.onRequestPush?.();
            } finally {
              resyncPush();
            }
          },
        }
      : {}),
    openUrl: open,
    deepLink: open,
  });

  const finish = (m: InAppMessage, onChange: (m: InAppMessage | null) => void = (x) => current?.(x)) => {
    onChange(null);
    if (!engine) return;
    if (tapped.delete(m.id)) engine.release(m);
    else engine.dismissed(m);
  };

  return {
    watch(onChange: (m: InAppMessage | null) => void): () => void {
      if (!engine) return () => undefined;
      current = onChange;
      const stop = engine.subscribe((m) => {
        onChange(m);
        void engine.shown(m);
      });
      const stopWithdrawals = engine.onWithdraw(() => onChange(null));
      return () => {
        stop();
        stopWithdrawals();
        current = null;
      };
    },
    /** A plain card (no design): the button taps through, the close button dismisses. */
    act(m: InAppMessage, how: 'clicked' | 'dismissed', onChange: (m: InAppMessage | null) => void) {
      onChange(null);
      if (!engine) return;
      if (how === 'dismissed') return engine.dismissed(m);
      engine.clicked(m);
      const link = m.actionUrl && safeUrl(m.actionUrl) ? m.actionUrl : null;
      if (link) {
        const kind = /^(https?:|\/)/i.test(link) ? 'openUrl' : 'deepLink';
        void runActions([{ type: kind, url: link }], env(m, { page: () => undefined }, () => undefined));
      }
    },
    /** A button or image area was pressed: reports the first tap, runs the actions in order, and closes if one says so. */
    async press(m: InAppMessage, actions: EngageAction[], label: string, ui: InAppUi, onChange?: (m: InAppMessage | null) => void) {
      if (countsAsTap(actions) && !tapped.has(m.id)) {
        tapped.add(m.id);
        engine?.tapped(m, label ? { button: label.slice(0, 60) } : {});
      }
      let close = false;
      await runActions(actions, env(m, ui, () => (close = true)));
      if (close) finish(m, onChange);
    },
    /** A button or image area in a slot: like `press`, but a close takes the message out of its slot for good. */
    async pressInSlot(m: InAppMessage, actions: EngageAction[], label: string, ui: InAppUi) {
      if (countsAsTap(actions) && !tapped.has(m.id)) {
        tapped.add(m.id);
        engine?.tapped(m, label ? { button: label.slice(0, 60) } : {});
      }
      let close = false;
      await runActions(actions, env(m, ui, () => (close = true)));
      if (close) engine?.slotClosed(m, tapped.delete(m.id));
    },
    /** A slot's close button. */
    closeSlot(m: InAppMessage) {
      engine?.slotClosed(m, tapped.delete(m.id));
    },
    /** A code block's copy button: copies without counting as a tap. */
    copy(m: InAppMessage, text: string, ui: InAppUi) {
      return runActions([{ type: 'copy', value: text }], env(m, ui, () => undefined));
    },
    /** A rating block was answered. */
    rate(m: InAppMessage, event: string, value: number) {
      engage.track(event, { message: m.id, value: String(value) });
    },
    /** The message was closed by the close button, the back button or a tap outside. */
    dismiss(m: InAppMessage, onChange?: (m: InAppMessage | null) => void) {
      finish(m, onChange);
    },
    /** Hands a custom design to the app; it draws it, the controller keeps the reports right. */
    custom(m: InAppMessage, onCustom: (info: CustomInApp) => void, onChange?: (m: InAppMessage | null) => void) {
      let ended = false;
      onCustom({
        id: m.id,
        custom: m.design?.custom ?? {},
        ...(m.design?.size ? { size: m.design.size } : {}),
        tap: (button) => {
          if (ended || tapped.has(m.id)) return;
          tapped.add(m.id);
          engine?.tapped(m, button ? { button: button.slice(0, 60) } : {});
        },
        close: () => {
          if (ended) return;
          ended = true;
          finish(m, onChange);
        },
      });
    },
  };
};
