import type { ChatSnapshot, ChatUser, FtEngage, FtEngageChat } from '@ft-engage/sdk';

export interface AppStateLike {
  addEventListener(type: 'change', fn: (state: string) => void): { remove(): void };
}

/**
 * Runs one chat for a screen: starts it with the chat key, reports every change, keeps the live socket open only
 * while the app is in front, and tidies up when the screen goes. `useChat` wraps this for React.
 */
export const chatController = (engage: FtEngage, chatKey: string, user: ChatUser | undefined, appState: AppStateLike | null, onChange: (s: ChatSnapshot, chat: FtEngageChat) => void) => {
  let chat: FtEngageChat | null = null;
  let closed = false;
  let unsubscribe = () => {};
  const app = appState?.addEventListener('change', (s) => (s === 'active' ? chat?.show() : chat?.hide()));
  const ready = engage.chat(chatKey, user ? { user } : {}).then((c) => {
    if (closed) {
      c.dispose();
      return null;
    }
    chat = c;
    unsubscribe = c.subscribe((s) => onChange(s, c));
    c.show();
    return c;
  });
  return {
    ready,
    close() {
      closed = true;
      app?.remove();
      unsubscribe();
      chat?.dispose();
      chat = null;
    },
  };
};
