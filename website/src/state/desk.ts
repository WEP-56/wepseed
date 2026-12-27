import { createStore } from '@/lib/store';

export type Tab = 'new' | 'me' | 'explore' | 'set';
export type ListId = 'bookmarks' | 'chats' | 'traces' | 'sources';

export type Spec =
  | { kind: 'article'; id: string }
  | { kind: 'source'; id: string }
  | { kind: 'comments'; id: string; at?: string }
  | { kind: 'web'; id: string }
  | { kind: 'list'; id: ListId }
  | { kind: 'radar'; id: string };

export type Pane = { key: number; spec: Spec; depth: number };

type Desk = {
  tab: Tab;
  /** 从下往上叠着的纸，不含底层 */
  panes: Pane[];
  /** 正在滑出桌面的纸 */
  leaving: Pane[];
  /** 0 = 底层，1.. = panes[focus - 1] */
  focus: number;
};

export const desk = createStore<Desk>({ tab: 'new', panes: [], leaving: [], focus: 0 });

let seq = 0;
const same = (a: Spec, b: Spec) => a.kind === b.kind && a.id === b.id;

/** 在第 depth 层上翻出一张新纸，原先压在那里的先收走 */
export function openSheet(depth: number, spec: Spec) {
  const { panes, leaving } = desk.get();
  const next = panes[depth];
  if (next && same(next.spec, spec)) {
    desk.set({ panes: panes.map((p) => (p === next ? { ...p, spec } : p)), focus: depth + 1 });
    return;
  }
  desk.set({
    panes: [...panes.slice(0, depth), { key: ++seq, spec, depth: depth + 1 }],
    leaving: [...leaving, ...panes.slice(depth)],
    focus: depth + 1,
  });
}

/** 打开订阅源：如果它就压在下面，直接回到那一层 */
export function openSource(depth: number, id: string) {
  const below = desk.get().panes.findIndex((p, i) => i < depth && same(p.spec, { kind: 'source', id }));
  if (below >= 0) focusLayer(below + 1);
  else openSheet(depth, { kind: 'source', id });
}

export function focusLayer(layer: number) {
  const { panes, focus } = desk.get();
  const next = Math.max(0, Math.min(panes.length, layer));
  if (next !== focus) desk.set({ focus: next });
}

/** 收起第 depth 层以及压在它上面的所有纸 */
export function closeSheet(depth: number) {
  const { panes, leaving, focus } = desk.get();
  if (depth < 1 || depth > panes.length) return;
  desk.set({
    panes: panes.slice(0, depth - 1),
    leaving: [...leaving, ...panes.slice(depth - 1)],
    focus: Math.min(focus, depth - 1),
  });
}

export const closeTop = () => closeSheet(desk.get().panes.length);

export function dropSheet(key: number) {
  desk.set((s) => ({ leaving: s.leaving.filter((p) => p.key !== key) }));
}

export function switchTab(tab: Tab) {
  const { tab: now, panes, leaving } = desk.get();
  if (tab === now) focusLayer(0);
  else desk.set({ tab, panes: [], leaving: [...leaving, ...panes], focus: 0 });
}
