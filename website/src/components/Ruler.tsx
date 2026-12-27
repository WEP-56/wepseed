import { useCallback, useEffect, useLayoutEffect, useRef, useState, type RefObject } from 'react';
import { glide } from '@/lib/scroll';

type Mark = { tick: number; top: number };

const TICKS = 33;
const near = (distance: number, width: number) => Math.exp(-(distance * distance) / (2 * width * width));

/**
 * 纸页左缘的一排短横线。
 * 长的是章节，短的是刻度；正读到的地方线条略长、略深，像墨色随视线移动。
 */
export function Ruler({
  scroller,
  content,
  labels,
  show,
}: {
  scroller: RefObject<HTMLElement | null>;
  content: RefObject<HTMLElement | null>;
  /** 与正文中 data-heading 一一对应 */
  labels: string[];
  show: boolean;
}) {
  const ticks = useRef<(HTMLSpanElement | null)[]>([]);
  const progress = useRef(0);
  const pointer = useRef<number | null>(null);
  const [marks, setMarks] = useState<Mark[]>([]);
  const [hover, setHover] = useState<number | null>(null);
  const [scrollable, setScrollable] = useState(true);

  const paint = useCallback(() => {
    const at = progress.current * (TICKS - 1);
    const chapters = new Set(marks.map((m) => m.tick));
    ticks.current.forEach((el, i) => {
      if (!el) return;
      const chapter = chapters.has(i);
      const reading = near(i - at, 1.5);
      const touched = pointer.current === null ? 0 : near(i - pointer.current, 1.4);
      el.style.width = `${(chapter ? 14 : 8) + reading * 8 + touched * 6}px`;
      el.style.opacity = `${Math.min(0.92, (chapter ? 0.4 : 0.17) + reading * 0.6 + touched * 0.25)}`;
    });
  }, [marks]);

  const measure = useCallback(() => {
    const box = scroller.current;
    const page = content.current;
    if (!box || !page) return;
    setScrollable(box.scrollHeight - box.clientHeight > 60);
    const origin = box.getBoundingClientRect().top - box.scrollTop;
    const tops = Array.from(page.querySelectorAll('[data-heading]'), (n) => n.getBoundingClientRect().top - origin);
    const next: Mark[] = [];
    tops.forEach((top, i) => {
      const raw = Math.round((top / box.scrollHeight) * (TICKS - 1));
      const floor = i ? next[i - 1].tick + 2 : 2;
      const ceiling = TICKS - 1 - (tops.length - 1 - i) * 2;
      next.push({ tick: Math.min(ceiling, Math.max(floor, raw)), top });
    });
    setMarks((old) =>
      old.length === next.length && old.every((m, i) => m.tick === next[i].tick && Math.abs(m.top - next[i].top) < 1) ? old : next,
    );
  }, [scroller, content]);

  const track = useCallback(() => {
    const box = scroller.current;
    if (!box) return;
    const max = box.scrollHeight - box.clientHeight;
    const t = max > 0 ? box.scrollTop / max : 0;
    // 视线从窗口顶端慢慢移到底端，这样首尾章节都能被读到
    progress.current = (box.scrollTop + box.clientHeight * t) / box.scrollHeight;
    paint();
  }, [scroller, paint]);

  useLayoutEffect(() => {
    measure();
    const watch = new ResizeObserver(() => {
      measure();
      track();
    });
    if (content.current) watch.observe(content.current);
    if (scroller.current) watch.observe(scroller.current);
    return () => watch.disconnect();
  }, [measure, track, content, scroller]);

  useEffect(() => {
    const box = scroller.current;
    if (!box) return;
    track();
    box.addEventListener('scroll', track, { passive: true });
    return () => box.removeEventListener('scroll', track);
  }, [scroller, track]);

  const jump = (i: number) => {
    const box = scroller.current;
    if (box && marks[i]) glide(box, marks[i].top - 104);
  };

  if (!scrollable) return null;

  return (
    <nav
      aria-label="章节"
      className="ruler"
      style={{ opacity: show ? 1 : 0, pointerEvents: show ? 'auto' : 'none' }}
      onPointerMove={(e) => {
        const box = e.currentTarget.getBoundingClientRect();
        const at = ((e.clientY - box.top) / box.height) * (TICKS - 1);
        pointer.current = at;
        const passed = marks.filter((m) => m.tick <= at + 0.9).length;
        setHover(passed ? passed - 1 : null);
        paint();
      }}
      onPointerLeave={() => {
        pointer.current = null;
        setHover(null);
        paint();
      }}
      onClick={() => {
        if (hover !== null) jump(hover);
        else if (scroller.current) glide(scroller.current, 0);
      }}
    >
      {Array.from({ length: TICKS }, (_, i) => (
        <span
          key={i}
          ref={(el) => {
            ticks.current[i] = el;
          }}
          className="ruler-tick"
          style={{ top: `${(i / (TICKS - 1)) * 100}%`, width: 8, opacity: 0.17 }}
        />
      ))}
      {marks.map((_, i) => (
        <button
          key={i}
          type="button"
          className="sr-only"
          onFocus={() => setHover(i)}
          onBlur={() => setHover(null)}
          onClick={(e) => {
            e.stopPropagation();
            jump(i);
          }}
        >
          {labels[i]}
        </button>
      ))}
      <span
        className="ruler-label"
        data-on={hover !== null}
        style={{ top: `${((marks[hover ?? 0]?.tick ?? 0) / (TICKS - 1)) * 100}%` }}
      >
        {hover !== null ? labels[hover] : ''}
      </span>
    </nav>
  );
}
