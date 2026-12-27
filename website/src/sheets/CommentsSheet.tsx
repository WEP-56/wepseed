import { useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react';
import { ArrowUp, X } from 'lucide-react';
import { Monogram } from '@/components/Monogram';
import { SheetBar, type SheetProps } from '@/components/SheetBar';
import { netizenById } from '@/data/netizens';
import type { Comment } from '@/data/types';
import { glide } from '@/lib/scroll';
import { relativeTime } from '@/lib/time';
import { library, speak } from '@/state/library';
import { spotlight } from '@/state/spotlight';
import { cn } from '@/utils/cn';

type Target = { root: string; to: string };

export function CommentsSheet({ id, at, depth, narrow, overDock, tail }: SheetProps & { id: string; at?: string }) {
  const comments = library.use((s) => s.comments);
  const muted = library.use((s) => s.prefs.muted);
  const me = library.use((s) => s.prefs.name);
  const typing = library.use((s) => s.typing[id]);
  const [target, setTarget] = useState<Target | null>(null);
  const [draft, setDraft] = useState('');
  const scroller = useRef<HTMLDivElement>(null);
  const field = useRef<HTMLTextAreaElement>(null);

  const visible = useMemo(
    () => comments.filter((c) => c.article === id && (c.by === 'me' || !muted.includes(c.by))),
    [comments, muted, id],
  );
  const roots = visible.filter((c) => !c.parent);
  const nameOf = (by: string) => (by === 'me' ? me : netizenById.get(by)!.name);

  // 从页边圆标进来时，直接停在那一条
  useEffect(() => {
    if (!at) return;
    const box = scroller.current;
    const row = box?.querySelector<HTMLElement>(`[data-comment="${at}"]`);
    if (box && row) glide(box, row.offsetTop - box.clientHeight * 0.24, 700);
  }, [at]);

  // 新的话落下来时，跟到末尾
  const count = visible.length;
  const seen = useRef(count);
  useEffect(() => {
    const box = scroller.current;
    if (box && (count > seen.current || typing)) glide(box, box.scrollHeight, 620);
    seen.current = count;
  }, [count, typing]);

  useEffect(() => () => spotlight.set({ article: null, on: null }), []);

  useLayoutEffect(() => {
    const el = field.current;
    if (!el) return;
    el.style.height = 'auto';
    el.style.height = `${Math.min(120, el.scrollHeight)}px`;
  }, [draft]);

  const send = () => {
    const text = draft.trim();
    if (!text) return;
    speak(id, text, target?.root, target?.to);
    setDraft('');
    setTarget(null);
  };

  const row = (c: Comment, root: string, compact = false) => (
    <div
      key={c.id}
      data-comment={c.id}
      className={cn('-mx-3 flex gap-3.5 rounded-[14px] px-3', compact ? 'mt-5' : 'py-1', at === c.id && 'glow')}
      onMouseEnter={() => c.on && spotlight.set({ article: id, on: c.on })}
      onMouseLeave={() => c.on && spotlight.set({ article: null, on: null })}
    >
      <Monogram name={nameOf(c.by)} size={compact ? 26 : 32} filled={c.by !== 'me'} className="mt-0.5" />
      <div className="min-w-0 flex-1">
        <div className="flex items-baseline gap-2.5">
          <span className="text-[13.5px] font-semibold">{nameOf(c.by)}</span>
          <span className="text-[12px] text-ink-3">{relativeTime(c.at)}</span>
        </div>
        <p className="mt-1.5 whitespace-pre-wrap text-[15px] leading-[1.8]">{c.text}</p>
        {c.by !== 'me' && (
          <button
            type="button"
            className="mt-1 py-1 text-[12.5px] text-ink-3 transition-colors duration-300 hover:text-ink"
            onClick={() => {
              setTarget({ root, to: c.by });
              field.current?.focus();
            }}
          >
            回复
          </button>
        )}
      </div>
    </div>
  );

  const typingRoot = typing ? [...visible].reverse().find((c) => c.by === 'me') : undefined;

  return (
    <>
      <div ref={scroller} data-scroller tabIndex={-1} className="scroller absolute inset-0">
        <div style={{ padding: narrow ? 'calc(var(--safe-top) + 72px) 22px 0' : '84px 36px 0 40px' }}>
          <h2 className="text-[26px] font-bold leading-none tracking-[-0.02em]">网友</h2>
          <div className="mt-9 space-y-8">
            {roots.map((root) => (
              <div key={root.id} className="arrive">
                {row(root, root.id)}
                <div className="pl-[46px]">
                  {visible.filter((c) => c.parent === root.id).map((c) => row(c, root.id, true))}
                  {typing && (typingRoot?.parent ?? typingRoot?.id) === root.id && (
                    <div className="arrive mt-5 flex items-center gap-3.5">
                      <Monogram name={nameOf(typing)} size={26} />
                      <span className="typing flex gap-1.5" aria-label={`${nameOf(typing)}正在回复`}>
                        <i />
                        <i />
                        <i />
                      </span>
                    </div>
                  )}
                </div>
              </div>
            ))}
          </div>
        </div>
        <div style={{ height: overDock ? 210 : 150 }} />
      </div>

      <SheetBar depth={depth} narrow={narrow} tail={tail} />

      <div
        className="absolute inset-x-0 bottom-0 z-[4]"
        style={{
          padding: `28px ${narrow ? 14 : 28}px ${overDock ? 88 : narrow ? 14 : 22}px`,
          background: 'linear-gradient(transparent, var(--sheet) 28px)',
        }}
      >
        {target && (
          <div className="arrive mb-2 flex items-center px-4 text-[12.5px] text-ink-2">
            回复 {nameOf(target.to)}
            <button type="button" aria-label="取消回复" className="ml-1.5 p-1 text-ink-3 hover:text-ink" onClick={() => setTarget(null)}>
              <X size={13} />
            </button>
          </div>
        )}
        <div className="flex items-end gap-2 rounded-[24px] bg-wash p-[5px] pl-[18px]">
          <textarea
            ref={field}
            rows={1}
            value={draft}
            placeholder="说点什么"
            aria-label="说点什么"
            onChange={(e) => setDraft(e.target.value)}
            onKeyDown={(e) => {
              if (e.key === 'Enter' && !e.shiftKey && !e.nativeEvent.isComposing) {
                e.preventDefault();
                send();
              }
            }}
            className="scroller min-w-0 flex-1 resize-none bg-transparent py-[7px] text-[14.5px] leading-[24px] outline-none placeholder:text-ink-3"
          />
          <button
            type="button"
            aria-label="发送"
            disabled={!draft.trim()}
            onClick={send}
            className="grid size-[38px] shrink-0 place-items-center rounded-full bg-solid text-on-solid transition-opacity duration-300 disabled:opacity-20"
          >
            <ArrowUp size={18} strokeWidth={2.2} />
          </button>
        </div>
      </div>
    </>
  );
}
