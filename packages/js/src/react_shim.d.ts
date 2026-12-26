// Only what `react.ts` uses, so this package builds without React installed. Apps use their own React types.
declare module 'react' {
  export type ReactElement = any;
  export function createElement(type: unknown, props?: Record<string, unknown> | null): ReactElement;
  export function useEffect(effect: () => void | (() => void), deps?: unknown[]): void;
  export function useRef<T>(initial: T): { current: T };
}
