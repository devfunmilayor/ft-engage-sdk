// Draws a component with the stubs above. Import this before the module under test.
import { registerHooks } from 'node:module';
import { runtime } from './react_stub.ts';

const stubs: Record<string, string> = {
  react: new URL('./react_stub.ts', import.meta.url).href,
  'react-native': new URL('./react_native_stub.ts', import.meta.url).href,
};
registerHooks({
  resolve: (specifier, context, next) => (stubs[specifier] ? { url: stubs[specifier]!, shortCircuit: true } : next(specifier, context)),
});

export interface Node {
  type: string;
  props: Record<string, any>;
  children: Array<Node | string>;
}

export const render = (component: unknown, props: Record<string, unknown> = {}) => {
  const instances = new Map<string, any>();
  let tree: Array<Node | string> = [];
  let stale = true;
  const draw = (element: any, path: string): Array<Node | string> => {
    if (element === null || element === undefined || element === false) return [];
    if (typeof element === 'string' || typeof element === 'number') return [String(element)];
    if (Array.isArray(element)) return element.flatMap((e, i) => draw(e, `${path}.${e?.props?.key ?? i}`));
    const { type, props: p } = element;
    if (typeof type === 'function') {
      const id = `${path}/${type.name}:${p.key ?? ''}`;
      const instance = instances.get(id) ?? { slots: [], at: 0 };
      instances.set(id, instance);
      instance.at = 0;
      runtime.current = instance;
      return draw(type(p), id);
    }
    const { children, key: _key, ...rest } = p;
    return [{ type: String(type), props: rest, children: draw(children ?? [], `${path}/${String(type)}`) }];
  };
  runtime.dirty = () => {
    stale = true;
  };
  const root = () => ({ type: component, props });
  /** Draws until nothing changes, running effects and waiting for what they started. */
  const settle = async (): Promise<Array<Node | string>> => {
    for (let round = 0; round < 10; round++) {
      if (stale) {
        stale = false;
        runtime.dirty = () => {
          stale = true;
        };
        tree = draw(root(), '');
        for (const effect of runtime.effects.splice(0)) effect();
      }
      await new Promise((r) => setTimeout(r, 5));
      if (!stale) break;
    }
    return tree;
  };
  const all = (match: (n: Node) => boolean): Node[] => {
    const out: Node[] = [];
    const walk = (n: Node | string) => {
      if (typeof n === 'string') return;
      if (match(n)) out.push(n);
      n.children.forEach(walk);
    };
    tree.forEach(walk);
    return out;
  };
  /** Runs every effect's cleanup, so timers stop. */
  const unmount = () => {
    for (const instance of instances.values()) for (const slot of instance.slots) slot.cleanup?.();
    instances.clear();
  };
  return {
    settle,
    unmount,
    all,
    text: () => all((n) => n.type === 'Text').map((n) => n.children.join('')),
    /** A plain copy with functions named, so it can be saved and compared. */
    snapshot: () => JSON.parse(JSON.stringify(tree, (_k, v) => (typeof v === 'function' ? 'fn' : v === undefined ? null : v))),
  };
};
