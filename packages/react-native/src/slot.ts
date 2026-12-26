import { createElement as h, useEffect, useMemo, useRef, useState } from 'react';
import { Linking, PermissionsAndroid, Platform, View } from 'react-native';
import type { InAppMessage } from '@ft-engage/sdk';
import { inAppController } from './in_app_controller.ts';
import type { InAppControllerOptions } from './in_app_controller.ts';
import { SlotCard, useAnnounce } from './in_app_view.ts';
import type { EngageInAppProps } from './in_app_view.ts';

export interface EngageSlotProps extends Omit<EngageInAppProps, 'onCustom' | 'insets'> {
  /** The slot's id, such as `home_top`: lower-case letters, numbers and underscores. */
  id: string;
  /** The screen the slot is on, as you want the console to name it. The screen being tracked by default. */
  screen?: string;
}

/**
 * A place in your own screen that the console fills with a banner or a carousel, the highest priority one first:
 * `<EngageSlot engage={engage} id="home_top" />`. Empty takes no space. The slot is reported so the console can offer it.
 */
export const EngageSlot = ({ engage, id, screen, style = {}, theme, design, onOpenUrl, onAction, onCopy, onRequestPush, fonts }: EngageSlotProps) => {
  const engine = engage.inApp;
  // Read while drawing the first time, so cached content is there at once and the screen does not jump.
  const [message, setMessage] = useState<InAppMessage | null>(() => engine?.slotMessage(id) ?? null);
  const size = useRef<{ width?: number; height?: number }>({});
  const sources = { design, style, theme };
  useAnnounce(engage, sources);
  const controller = useMemo(() => {
    const options: InAppControllerOptions = {
      ...(onAction ? { onAction } : {}),
      ...(onCopy ? { onCopy } : {}),
      ...(onRequestPush ? { onRequestPush } : Platform.OS === 'android' ? { onRequestPush: () => PermissionsAndroid.request('android.permission.POST_NOTIFICATIONS') } : {}),
    };
    return inAppController(engage, onOpenUrl ?? ((url) => void Linking.openURL(url)), options);
  }, [engage, onOpenUrl, onAction, onCopy, onRequestPush]);
  const report = () => void engage.slotSeen({ id, ...(screen ? { screen } : {}), ...size.current });
  useEffect(() => {
    if (!engine) return;
    const fill = () => setMessage(engine.slotMessage(id));
    const stop = engine.onChange(fill);
    fill();
    report();
    void engine.refresh().catch(() => undefined);
    return stop;
  }, [engine, id, screen]);
  useEffect(() => {
    if (message) engine?.slotShown(message);
  }, [engine, message?.id]);
  return h(
    View,
    {
      style: { alignSelf: 'stretch' },
      onLayout: (e: { nativeEvent: { layout: { width: number; height: number } } }) => {
        const { width, height } = e.nativeEvent.layout;
        size.current = { ...(width ? { width } : {}), ...(height ? { height } : {}) };
        report();
      },
    },
    message?.design ? h(SlotCard, { key: message.id, message, design: message.design, controller, style, sources, fonts }) : null,
  );
};
