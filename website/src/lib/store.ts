import { useSyncExternalStore } from 'react';

/** 极小的外部状态：组件只订阅自己关心的那一片 */
export function createStore<T extends object>(initial: T) {
  let state = initial;
  const subs = new Set<() => void>();
  const subscribe = (fn: () => void) => {
    subs.add(fn);
    return () => {
      subs.delete(fn);
    };
  };

  return {
    get: () => state,
    set(patch: Partial<T> | ((s: T) => Partial<T>)) {
      state = { ...state, ...(typeof patch === 'function' ? patch(state) : patch) };
      subs.forEach((fn) => fn());
    },
    use<S>(select: (s: T) => S): S {
      return useSyncExternalStore(subscribe, () => select(state));
    },
  };
}
