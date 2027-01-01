import { useEffect, useMemo, useState } from 'react';
import { AppState } from 'react-native';
import type { ChatAttachment, ChatSnapshot, ChatUser, FtEngage, FtEngageChat } from '@ft-engage/sdk';
import { chatController } from './chat_controller.ts';

/**
 * Chat v2 as React state, with its own chat key from the console. `snapshot` holds everything to draw (messages with
 * ticks, replies, typing, the agent, ended and rating state, offline and paused status); the actions send text,
 * photos and voice notes (already compressed by your screen), mark messages read, end and rate the chat. It works
 * offline, and the live socket is open only while the app is in front. When the team asks to see the screen,
 * `snapshot.screen` is `asked`: show your own consent sheet and call `answerScreenShare`; while it is `on`, masked
 * frames of the app are sent for you (through this package's native module) and `stopScreenShare` ends it. When a
 * message used foul language `snapshot.conduct` holds the warning to show; call `dismissConduct` once it was seen.
 */
export const useChat = (engage: FtEngage | null, chatKey: string, options: { user?: ChatUser } = {}) => {
  const [snapshot, setSnapshot] = useState<ChatSnapshot | null>(null);
  const [chat, setChat] = useState<FtEngageChat | null>(null);
  useEffect(() => {
    if (!engage) return;
    const c = chatController(engage, chatKey, options.user, AppState, (s, live) => {
      setSnapshot(s);
      setChat(live);
    });
    return () => c.close();
  }, [engage, chatKey, options.user?.id, options.user?.hash]);
  const actions = useMemo(
    () => ({
      send: (text: string, replyTo?: string | null) => chat?.send(text, { replyTo: replyTo ?? null }),
      sendMedia: (kind: 'image' | 'voice' | 'file', bytes: Uint8Array | Blob, type: string, extra: Partial<ChatAttachment> = {}, caption = '', replyTo: string | null = null) =>
        chat?.sendMedia(kind, bytes, type, extra, caption, replyTo),
      typing: () => chat?.typing(),
      seen: () => chat?.seen(),
      talkToPerson: () => chat?.talkToPerson(),
      end: () => chat?.end(),
      rate: (rating: number, comment?: string) => chat?.rate(rating, comment),
      captured: (event: 'screenshot' | 'recording_started' | 'recording_stopped') => chat?.captured(event),
      answerScreenShare: (accept: boolean) => chat?.answerScreenShare(accept),
      stopScreenShare: () => chat?.stopScreenShare(),
      dismissConduct: () => chat?.dismissConduct(),
      setNotifications: (on: boolean) => chat?.setNotifications(on),
      startNewChat: () => chat?.startNewChat(),
      remove: (messageId: string) => chat?.remove(messageId),
      /** The customer's reaction on a message, or null to take it off. Only while `message.reactions` is present. */
      react: async (messageId: string, emoji: string | null) => (chat ? chat.react(messageId, emoji) : false),
      loadOlder: () => chat?.loadOlder(),
      mediaUrl: async (key: string) => (chat ? chat.mediaUrl(key) : null),
    }),
    [chat],
  );
  return { snapshot, chat, ...actions };
};
