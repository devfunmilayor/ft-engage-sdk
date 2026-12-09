import type { ChatSnapshot, ChatUser, FtEngage, FtEngageChat } from '@ft-engage/sdk';
import { frameCapture, type FrameCapture } from './frames.ts';

export interface AppStateLike {
  addEventListener(type: 'change', fn: (state: string) => void): { remove(): void };
}

/**
 * Runs one chat for a screen: starts it with the chat key, reports every change, keeps the live socket open only
 * while the app is in front, sends masked frames of the app while the customer shares their screen, and tidies up when
 * the screen goes. `useChat` wraps this for React.
 */
export const chatController = (
  engage: FtEngage,
  chatKey: string,
  user: ChatUser | undefined,
  appState: AppStateLike | null,
  onChange: (s: ChatSnapshot, chat: FtEngageChat) => void,
  capture: () => FrameCapture | null = frameCapture,
) => {
  let chat: FtEngageChat | null = null;
  let closed = false;
  let unsubscribe = () => {};
  let loop: ReturnType<typeof setInterval> | null = null;
  let lastHash = '';
  let lastSent = 0;
  let busy = false;
  const tick = async (c: FtEngageChat) => {
    const take = capture();
    if (busy || !take) return;
    busy = true;
    try {
      const shot = await take('inputs', 400);
      if (!shot || shot.kind !== 'image') return;
      if (shot.hash === lastHash && Date.now() - lastSent < 20_000) return;
      if (await c.sendScreenFrame(`data:${shot.mime};base64,${shot.data}`)) {
        lastHash = shot.hash;
        lastSent = Date.now();
      }
    } catch {
      return;
    } finally {
      busy = false;
    }
  };
  const follow = (s: ChatSnapshot, c: FtEngageChat) => {
    if (s.screen === 'on' && !loop) {
      lastHash = '';
      loop = setInterval(() => void tick(c), 500);
      void tick(c);
    } else if (s.screen !== 'on' && loop) {
      clearInterval(loop);
      loop = null;
    }
  };
  const app = appState?.addEventListener('change', (s) => (s === 'active' ? chat?.show() : chat?.hide()));
  const ready = engage.chat(chatKey, user ? { user } : {}).then((c) => {
    if (closed) {
      c.dispose();
      return null;
    }
    chat = c;
    unsubscribe = c.subscribe((s) => {
      follow(s, c);
      onChange(s, c);
    });
    c.show();
    return c;
  });
  return {
    ready,
    close() {
      closed = true;
      if (loop) clearInterval(loop);
      loop = null;
      app?.remove();
      unsubscribe();
      chat?.dispose();
      chat = null;
    },
  };
};
