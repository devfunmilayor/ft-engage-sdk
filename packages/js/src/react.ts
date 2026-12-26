// React components for the web: the same drawing as `mountInApp` and `mountSlot`, as elements.
import { createElement, useEffect, useRef } from 'react';
import type { ReactElement } from 'react';
import type { FtEngage } from './client.ts';
import { mountInApp, mountSlot } from './in_app_view.ts';
import type { MountInAppOptions, MountSlotOptions } from './in_app_view.ts';

export type { MountInAppOptions, MountSlotOptions } from './in_app_view.ts';

export interface EngageInAppProps extends Omit<MountInAppOptions, 'document'> {
  engage: FtEngage;
}

export interface EngageSlotProps extends Omit<MountSlotOptions, 'document'> {
  engage: FtEngage;
  /** The slot's id, such as `home_top`: lower-case letters, numbers and underscores. */
  id: string;
  className?: string;
}

/** The callbacks of the latest render, so a new function each render does not remount anything. */
const latest = <T extends object>(ref: { current: T }): T => ({
  ...ref.current,
  ...Object.fromEntries(
    Object.entries(ref.current)
      .filter(([, v]) => typeof v === 'function')
      .map(([k]) => [k, (...args: unknown[]) => (ref.current as Record<string, any>)[k]?.(...args)]),
  ),
});

/** Draws in-app messages over your app. Put it once near the root, unless `autoTrack` already draws them. */
export const EngageInApp = ({ engage, ...options }: EngageInAppProps): null => {
  const held = useRef(options);
  held.current = options;
  useEffect(() => mountInApp(engage, latest(held)), [engage]);
  return null;
};

/** A place in your page that the console fills: `<EngageSlot engage={engage} id="home_top" />`. Empty takes no space. */
export const EngageSlot = ({ engage, id, className, ...options }: EngageSlotProps): ReactElement => {
  const element = useRef<HTMLElement | null>(null);
  const held = useRef(options);
  held.current = options;
  useEffect(() => (element.current ? mountSlot(engage, element.current, id, latest(held)) : undefined), [engage, id, options.screen]);
  return createElement('div', { ref: element, ...(className ? { className } : {}) });
};
