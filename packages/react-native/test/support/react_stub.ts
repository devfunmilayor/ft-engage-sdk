// A small stand-in for `react`, enough to draw the SDK's components into a plain tree in Node.
type Slot = { value?: unknown; deps?: unknown[] | undefined; cleanup?: void | (() => void) };
type Instance = { slots: Slot[]; at: number };

export const runtime: { current: Instance | null; effects: Array<() => void>; dirty: () => void } = { current: null, effects: [], dirty: () => undefined };

export const createElement = (type: unknown, props?: Record<string, unknown> | null, ...children: unknown[]) => ({
  type,
  props: { ...(props ?? {}), ...(children.length ? { children } : {}) },
});

const slot = (): Slot => {
  const it = runtime.current!;
  return (it.slots[it.at++] ??= {});
};
const changed = (a: unknown[] | undefined, b: unknown[] | undefined) => !a || !b || a.length !== b.length || a.some((v, i) => !Object.is(v, b[i]));

export const useState = <T>(initial: T | (() => T)): [T, (next: T | ((previous: T) => T)) => void] => {
  const s = slot();
  if (!('value' in s)) s.value = typeof initial === 'function' ? (initial as () => T)() : initial;
  return [
    s.value as T,
    (next) => {
      const value = typeof next === 'function' ? (next as (p: T) => T)(s.value as T) : next;
      if (Object.is(value, s.value)) return;
      s.value = value;
      runtime.dirty();
    },
  ];
};

export const useMemo = <T>(factory: () => T, deps: unknown[]): T => {
  const s = slot();
  if (changed(s.deps, deps)) {
    s.value = factory();
    s.deps = deps;
  }
  return s.value as T;
};
export const useCallback = <T>(callback: T, deps: unknown[]): T => useMemo(() => callback, deps);
export const useRef = <T>(initial: T): { current: T } => useMemo(() => ({ current: initial }), []);
export const useEffect = (effect: () => void | (() => void), deps?: unknown[]) => {
  const s = slot();
  if (deps === undefined || changed(s.deps, deps)) {
    s.deps = deps;
    runtime.effects.push(() => {
      s.cleanup?.();
      s.cleanup = effect();
    });
  }
};
