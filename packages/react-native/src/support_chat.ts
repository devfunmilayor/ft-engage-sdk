import { useCallback, useEffect, useState } from 'react';
import type { FtEngage, Handoff, SupportCall, SupportChat } from '@ft-engage/sdk';

/**
 * Support chat as React state. Loads the chat, pushes live replies while the component is mounted (needs
 * `liveEndpoint`), and gives `send` and `talkToPerson`. For calls, install react-native-webrtc and call its
 * `registerGlobals()` once at start-up; then `call()` and `answer(id)` work as on the web.
 */
export const useSupportChat = (engage: FtEngage | null, who: { name?: string; email?: string } = {}) => {
  const [chat, setChat] = useState<SupportChat | null>(null);
  const [sending, setSending] = useState(false);
  useEffect(() => {
    if (!engage) return;
    let live = true;
    void engage.supportChat().then((c) => live && c && setChat(c));
    const stop = engage.watchSupportChat((c) => live && c && setChat(c));
    return () => {
      live = false;
      stop();
    };
  }, [engage]);
  const send = useCallback(
    async (body: string): Promise<boolean> => {
      if (!engage) return false;
      setSending(true);
      const next = await engage.sendSupportMessage(body, { ...who, current: chat });
      setSending(false);
      if (next) setChat(next);
      return next !== null;
    },
    [engage, chat, who.name, who.email],
  );
  const talkToPerson = useCallback(async (): Promise<Handoff> => (engage ? engage.talkToPerson() : 'failed'), [engage]);
  const call = useCallback(async (): Promise<SupportCall | null> => (engage ? engage.callSupport() : null), [engage]);
  const answer = useCallback(async (id: string): Promise<SupportCall | null> => (engage ? engage.answerSupportCall(id) : null), [engage]);
  return { chat, sending, send, talkToPerson, call, answer };
};
