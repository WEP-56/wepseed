import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { layoutDesk, NARROW, SLIVER, SPINE, TOP, type Placement } from '@/lib/layout';
import { ExplorePage } from '@/pages/ExplorePage';
import { MePage } from '@/pages/MePage';
import { NewPage } from '@/pages/NewPage';
import type { PageProps } from '@/pages/PageShell';
import { SetPage } from '@/pages/SetPage';
import { closeTop, desk, focusLayer, type Tab } from '@/state/desk';
import { library } from '@/state/library';
import { Dock, tabName } from './Dock';
import { markScrolled, Sheet, sinkOf } from './Sheet';
import { WindowControls } from './WindowControls';

const PAGES: Record<Tab, (props: PageProps) => React.ReactNode> = {
  new: NewPage,
  me: MePage,
  explore: ExplorePage,
  set: SetPage,
};

function useViewport() {
  const [view, setView] = useState(() => ({ W: window.innerWidth, H: window.innerHeight, still: false }));
  useEffect(() => {
    let timer = 0;
    const onResize = () => {
      setView({ W: window.innerWidth, H: window.innerHeight, still: true });
      window.clearTimeout(timer);
      timer = window.setTimeout(() => setView((v) => ({ ...v, still: false })), 160);
    };
    window.addEventListener('resize', onResize);
    return () => {
      window.removeEventListener('resize', onResize);
      window.clearTimeout(timer);
    };
  }, []);
  return view;
}

const typing = () => {
  const el = document.activeElement;
  return el instanceof HTMLTextAreaElement || el instanceof HTMLInputElement || el instanceof HTMLSelectElement;
};

/** 读文章时手停下来超过这么久，工具就慢慢隐去 */
const HUSH = 9000;

function useHush(reading: boolean) {
  const [hush, setHush] = useState(false);
  useEffect(() => {
    if (!reading) return;
    let timer = 0;
    const wake = () => {
      setHush(false);
      window.clearTimeout(timer);
      timer = window.setTimeout(() => setHush(true), HUSH);
    };
    wake();
    const events = ['pointermove', 'pointerdown', 'keydown'] as const;
    events.forEach((e) => window.addEventListener(e, wake, { passive: true }));
    return () => {
      events.forEach((e) => window.removeEventListener(e, wake));
      window.clearTimeout(timer);
      setHush(false);
    };
  }, [reading]);
  return hush;
}

export function Desk({ away, onMinimize, onClose }: { away: boolean; onMinimize: () => void; onClose: () => void }) {
  const { W, H, still } = useViewport();
  const { tab, panes, leaving, focus } = desk.use((s) => s);
  const toast = library.use((s) => s.toast);
  const narrow = W < NARROW;
  const top = narrow ? 0 : TOP;
  const stage = useRef<HTMLDivElement>(null);
  const [nudge, setNudge] = useState(0);

  const focused = panes[focus - 1]?.spec.kind;
  const hush = useHush(!narrow && (focused === 'article' || focused === 'web'));

  const plan = useMemo(() => layoutDesk(panes.map((p) => p.spec.kind), focus, W), [panes, focus, W]);
  const places = useRef(new Map<number, Placement>());
  panes.forEach((p, i) => places.current.set(p.key, plan.sheets[i]));

  // 去过的底层页保留着，回来时还停在原处
  const [visited, setVisited] = useState<Tab[]>(['new']);
  if (!visited.includes(tab)) setVisited([...visited, tab]);

  /** 往桌子的哪一侧挪一张纸 */
  const step = useCallback(
    (dir: 1 | -1) => {
      const open = plan.sheets.flatMap((p, i) => (p.mode === 'open' ? [i + 1] : []));
      const from = focus === 0 ? 0 : dir > 0 ? Math.max(...open) : Math.min(...open);
      focusLayer(from + dir);
    },
    [plan, focus],
  );

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.isComposing || away) return;
      if (e.key === 'Escape') {
        if (typing()) (document.activeElement as HTMLElement).blur();
        else closeTop();
      } else if (!typing() && !e.altKey && !e.metaKey && !e.ctrlKey) {
        if (e.key === 'ArrowLeft') step(-1);
        if (e.key === 'ArrowRight') step(1);
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [step, away]);

  // 横向滚动：先有一点阻力，过了那一下，整叠纸才滑过去
  useEffect(() => {
    const el = stage.current;
    if (!el || narrow) return;
    let pull = 0;
    let moved = false;
    let timer = 0;
    const onWheel = (e: WheelEvent) => {
      const sideways = e.shiftKey && !e.deltaX;
      const dx = sideways ? e.deltaY : e.deltaX;
      if (Math.abs(dx) < 2 || (!sideways && Math.abs(dx) < Math.abs(e.deltaY) * 1.2)) return;
      e.preventDefault();
      window.clearTimeout(timer);
      timer = window.setTimeout(() => {
        pull = 0;
        moved = false;
        setNudge(0);
      }, 150);
      if (moved) return;
      pull += dx;
      if (Math.abs(pull) > 96) {
        moved = true;
        setNudge(0);
        step(pull > 0 ? 1 : -1);
      } else {
        setNudge(Math.round(-pull * 0.2));
      }
    };
    el.addEventListener('wheel', onWheel, { passive: false });
    return () => {
      el.removeEventListener('wheel', onWheel);
      window.clearTimeout(timer);
    };
  }, [step, narrow]);

  // 底层内容的宽度；桌沿有纸脊时整体往左让一点
  const inner = narrow ? W - 40 : Math.min(1120, W - (W < 1100 ? 120 : 176));
  const margin = (W - inner) / 2;
  const reserved = focus === 0 && panes.length && !narrow ? panes.length * SPINE + 24 : 0;
  const shift = reserved > margin ? -Math.min(reserved - margin, margin - 20) : 0;
  const covered = focus > 0;
  // 底层也是一张纸：摊开时四周露出一线桌沿，被压住时连同内容一起收到上一张纸下面
  const page = narrow ? W : W - SLIVER * 2;
  const base = plan.base
    ? { x: plan.base.x, y: top + plan.base.y, width: plan.base.clip }
    : { x: narrow ? (covered ? Math.round(-W * 0.24) : 0) : SLIVER, y: top, width: page };

  const sheets = [...leaving, ...panes].sort((a, b) => a.key - b.key);

  return (
    <div
      className="window"
      data-still={still}
      data-away={away}
      data-hush={hush}
      data-narrow={narrow}
      inert={away}
      style={{ '--safe-top': narrow && window.matchMedia('(pointer: fine)').matches ? `${TOP}px` : '0px' } as React.CSSProperties}
    >
      <div ref={stage} className="stage" style={{ transform: `translate3d(${nudge}px, 0, 0)` }}>
        <main
          className="sheet"
          data-base="true"
          data-mode={plan.base ? 'spine' : narrow && covered ? 'under' : 'open'}
          data-flat={narrow}
          style={
            {
              '--sink': sinkOf(plan.base?.sink ?? 0),
              width: base.width,
              height: H - top + 24,
              zIndex: 1,
              transform: `translate3d(${base.x}px, ${base.y}px, 0)`,
            } as React.CSSProperties
          }
        >
          <div className="sheet-body" style={{ width: page, height: H - top, translate: `${shift}px 0` }} inert={covered}>
            {visited.map((t) => {
              const Page = PAGES[t];
              return (
                <div key={t} className="base-page" data-on={t === tab} inert={t !== tab} onScrollCapture={markScrolled}>
                  <Page W={page} H={H - top} narrow={narrow} inner={inner} />
                </div>
              );
            })}
          </div>
          <button type="button" className="spine" tabIndex={plan.base ? 0 : -1} aria-hidden={!plan.base} aria-label={tabName(tab)} onClick={() => focusLayer(0)}>
            <span className="spine-title" data-big="true">
              {tabName(tab)}
            </span>
          </button>
        </main>

        {sheets.map((pane) => {
          const index = panes.indexOf(pane);
          return (
            <Sheet
              key={pane.key}
              pane={pane}
              place={places.current.get(pane.key)!}
              W={W}
              H={H}
              top={top}
              narrow={narrow}
              active={index >= 0 && focus === index + 1}
              exiting={index < 0}
            />
          );
        })}
      </div>

      <Dock narrow={narrow} hidden={narrow && covered} />
      <WindowControls onMinimize={onMinimize} onClose={onClose} />

      <div role="status" className="pointer-events-none absolute inset-x-0 bottom-[86px] z-[65] flex justify-center">
        {toast && <span className="arrive rounded-[12px] bg-solid px-4 py-2.5 text-[13.5px] leading-none text-on-solid">{toast}</span>}
      </div>
    </div>
  );
}
