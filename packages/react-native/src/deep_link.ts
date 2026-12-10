import { useEffect, useRef, useState } from 'react';
import type { EngageDeepLink, FtEngage } from '@ft-engage/sdk';

let active: FtEngage | null = null;
const waiting = new Set<() => void>();

/** Remembers the started SDK so `useDeepLink(callback)` can find it. `initEngage` calls this. */
export const setActiveEngage = (engage: FtEngage | null): void => {
  active = engage;
  for (const wake of [...waiting]) wake();
};

/** Listens for where links lead; a link that arrived earlier is handed over once. Returns the function that stops. */
export const watchDeepLinks = (engage: FtEngage, callback: (link: EngageDeepLink) => void): (() => void) => engage.onDeepLink(callback);

/**
 * Calls `callback` with each link that opens the app or led to the install (`deferred` is true for that one), for
 * example `useDeepLink((l) => navigation.navigate(l.route ?? 'Home', l.params))`. Pass `engage` from `initEngage`, or
 * leave it out to use the one `initEngage` started. A link that arrives before this runs is delivered when it does.
 */
export function useDeepLink(callback: (link: EngageDeepLink) => void): void;
export function useDeepLink(engage: FtEngage | null, callback: (link: EngageDeepLink) => void): void;
export function useDeepLink(first: FtEngage | null | ((link: EngageDeepLink) => void), second?: (link: EngageDeepLink) => void): void {
  const callback = typeof first === 'function' ? first : second;
  const given = typeof first === 'function' ? undefined : first;
  const [found, setFound] = useState<FtEngage | null>(active);
  useEffect(() => {
    if (given !== undefined) return;
    const wake = () => setFound(active);
    waiting.add(wake);
    wake();
    return () => void waiting.delete(wake);
  }, [given]);
  const latest = useRef(callback);
  latest.current = callback;
  const engage = given === undefined ? found : given;
  useEffect(() => {
    if (!engage) return;
    return watchDeepLinks(engage, (link) => latest.current?.(link));
  }, [engage]);
}
