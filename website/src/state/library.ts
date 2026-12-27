import { articleById, initiallyRead, initiallySaved } from '@/data/articles';
import { initialComments, netizenById, netizens, replies } from '@/data/netizens';
import { sources } from '@/data/sources';
import { initialTrail } from '@/data/trail';
import type { Comment, Source, TrailEvent } from '@/data/types';
import { createStore } from '@/lib/store';
import { isToday } from '@/lib/time';

export type Prefs = {
  theme: 'light' | 'dark' | 'system';
  scale: number;
  name: string;
  explore: boolean;
  refresh: number;
  /** 暂时不发言的网友 */
  muted: string[];
};

const PREFS_KEY = 'wepseed.prefs';
const defaults: Prefs = { theme: 'light', scale: 1, name: '旅人', explore: true, refresh: 30, muted: [] };

function loadPrefs(): Prefs {
  try {
    return { ...defaults, ...JSON.parse(localStorage.getItem(PREFS_KEY) ?? '{}') };
  } catch {
    return defaults;
  }
}

export const library = createStore({
  sources,
  read: new Set(initiallyRead),
  saved: new Set(initiallySaved),
  trail: initialTrail,
  comments: initialComments,
  /** 哪篇文章下，谁正在打字 */
  typing: {} as Record<string, string | undefined>,
  prefs: loadPrefs(),
  toast: '',
});

let toastTimer = 0;
export function toast(message: string) {
  library.set({ toast: message });
  window.clearTimeout(toastTimer);
  toastTimer = window.setTimeout(() => library.set({ toast: '' }), 2000);
}

export function setPrefs(patch: Partial<Prefs>) {
  const prefs = { ...library.get().prefs, ...patch };
  library.set({ prefs });
  try {
    localStorage.setItem(PREFS_KEY, JSON.stringify(prefs));
  } catch {
    /* 隐私模式下写不进去也没关系 */
  }
}

export const sourceOf = (id: string) => library.get().sources.find((s) => s.id === id)!;

/** 中西文之间留一个空格 */
const spaced = (s: string) => `${/^[\x21-\x7e]/.test(s) ? ' ' : ''}${s}${/[\x21-\x7e]$/.test(s) ? ' ' : ''}`;

function leaveTrace(event: TrailEvent) {
  library.set((s) => ({ trail: [event, ...s.trail.filter((e) => e.id !== event.id)] }));
}

export function markRead(id: string) {
  const { read, trail } = library.get();
  if (read.has(id)) return;
  library.set({ read: new Set(read).add(id) });
  const now = new Date();
  if (now.getHours() < 5 && !trail.some((e) => e.kind === 'nightOwl' && isToday(e.at))) {
    leaveTrace({ id: 'night', kind: 'nightOwl', at: now, title: '夜深了，还在读', subtitle: articleById.get(id)!.title.o, article: id });
  }
}

export function toggleSaved(id: string) {
  const saved = new Set(library.get().saved);
  const article = articleById.get(id)!;
  if (saved.delete(id)) {
    library.set((s) => ({ saved, trail: s.trail.filter((e) => !(e.kind === 'bookmark' && e.article === id)) }));
    return;
  }
  library.set({ saved: saved.add(id) });
  leaveTrace({
    id: `save-${id}`,
    kind: 'bookmark',
    at: new Date(),
    title: `收藏了${spaced(sourceOf(article.source).name)}`.trim(),
    subtitle: article.title.o,
    article: id,
  });
}

export function logDwell(id: string) {
  const article = articleById.get(id)!;
  if (library.get().trail.some((e) => e.kind === 'dwell' && e.article === id && isToday(e.at))) return;
  leaveTrace({
    id: `dwell-${id}`,
    kind: 'dwell',
    at: new Date(),
    title: `在${spaced(sourceOf(article.source).name)}停了一会儿`,
    subtitle: article.title.o,
    article: id,
  });
}

let seq = 0;

/** 说一句话；root 是所在的楼，to 是回给谁 */
export function speak(articleId: string, text: string, root?: string, to?: string) {
  const { prefs } = library.get();
  const mine: Comment = { id: `me-${++seq}`, article: articleId, by: 'me', text, at: new Date(), parent: root };
  library.set((s) => ({ comments: [...s.comments, mine] }));

  const awake = netizens.filter((n) => !prefs.muted.includes(n.id));
  const who = to && to !== 'me' ? to : awake[Math.floor(Math.random() * awake.length)]?.id;
  if (!who) return;

  const lines = replies[who];
  const line = lines[seq % lines.length];
  window.setTimeout(() => library.set((s) => ({ typing: { ...s.typing, [articleId]: who } })), 800);
  window.setTimeout(() => {
    library.set((s) => ({
      typing: { ...s.typing, [articleId]: undefined },
      comments: [
        ...s.comments,
        { id: `re-${seq}-${Date.now()}`, article: articleId, by: who, text: line, at: new Date(), parent: root ?? mine.id },
      ],
    }));
    const article = articleById.get(articleId)!;
    const about =
      article.lang === 'zh' ? `《${article.title.o.split('：')[0]}》` : `一篇${spaced(sourceOf(article.source).name)}`.trim();
    leaveTrace({
      id: `chat-${articleId}-${who}`,
      kind: 'chat',
      at: new Date(),
      title: `和${netizenById.get(who)!.name}聊了${about}`,
      subtitle: line,
      article: articleId,
      who,
    });
  }, 2800);
}

export function subscribe(source: Source) {
  const { sources: now } = library.get();
  if (now.some((s) => s.id === source.id)) return false;
  library.set({ sources: [...now, source] });
  return true;
}
