import { useEffect, useLayoutEffect, useRef, useState } from 'react';
import { articleById } from '@/data/articles';
import { radar } from '@/data/radar';
import { webPages } from '@/data/web';
import type { Placement } from '@/lib/layout';
import { ArticleSheet } from '@/sheets/ArticleSheet';
import { CommentsSheet } from '@/sheets/CommentsSheet';
import { ListSheet, listTitle } from '@/sheets/ListSheet';
import { RadarSheet } from '@/sheets/RadarSheet';
import { SourceSheet } from '@/sheets/SourceSheet';
import { WebSheet } from '@/sheets/WebSheet';
import { audio } from '@/state/audio';
import { dropSheet, focusLayer, type Pane } from '@/state/desk';
import { library } from '@/state/library';
import { Bars } from './Dock';
import { Monogram } from './Monogram';
import type { SheetProps } from './SheetBar';

function useSpine({ spec }: Pane): { title: string; mark?: { name: string; seed: string } } {
  const sources = library.use((s) => s.sources);
  switch (spec.kind) {
    case 'article': {
      const article = articleById.get(spec.id)!;
      const source = sources.find((s) => s.id === article.source)!;
      return { title: article.title.o, mark: { name: source.name, seed: source.id } };
    }
    case 'source': {
      const source = sources.find((s) => s.id === spec.id)!;
      return { title: source.name, mark: { name: source.name, seed: source.id } };
    }
    case 'radar': {
      const source = radar.find((r) => r.id === spec.id)!;
      return { title: source.name, mark: { name: source.name, seed: source.id } };
    }
    case 'web':
      return { title: webPages[spec.id].title.o };
    case 'list':
      return { title: listTitle[spec.id] };
    case 'comments':
      return { title: '网友' };
  }
}

function Content({ pane, ...props }: SheetProps & { pane: Pane }) {
  const { spec } = pane;
  switch (spec.kind) {
    case 'article':
      return <ArticleSheet {...props} id={spec.id} />;
    case 'source':
      return <SourceSheet {...props} id={spec.id} />;
    case 'comments':
      return <CommentsSheet {...props} id={spec.id} at={spec.at} />;
    case 'web':
      return <WebSheet {...props} id={spec.id} />;
    case 'list':
      return <ListSheet {...props} id={spec.id} />;
    case 'radar':
      return <RadarSheet {...props} id={spec.id} />;
  }
}

/** 压在下面的纸往暗处沉多少：第一层最明显，再往下越来越缓 */
export const sinkOf = (layers: number) => `${(46 * (1 - 0.55 ** layers)).toFixed(1)}%`;

/** 滚动之后，正文才需要从顶端淡出 */
export function markScrolled(e: React.UIEvent<HTMLElement>) {
  const box = e.target as HTMLElement;
  if (box.matches('[data-scroller]')) e.currentTarget.dataset.scrolled = String(box.scrollTop > 10);
}

/** 一张纸：从桌沿右侧滑进来，被压住时露出纸脊，收起时再滑回去 */
export function Sheet({
  pane,
  place,
  W,
  H,
  top,
  narrow,
  active,
  exiting,
}: {
  pane: Pane;
  place: Placement;
  W: number;
  H: number;
  top: number;
  narrow: boolean;
  active: boolean;
  exiting: boolean;
}) {
  const ref = useRef<HTMLElement>(null);
  const [inside, setInside] = useState(false);
  const { title, mark } = useSpine(pane);
  const sounding = audio.use((s) => s.playing && pane.spec.kind === 'article' && s.id === pane.spec.id);

  // 先落在桌外，再滑进来
  useLayoutEffect(() => {
    ref.current?.getBoundingClientRect();
    setInside(true);
  }, []);

  useEffect(() => {
    if (!exiting) return;
    const timer = window.setTimeout(() => dropSheet(pane.key), 820);
    return () => window.clearTimeout(timer);
  }, [exiting, pane.key]);

  useEffect(() => {
    if (active && inside) ref.current?.querySelector<HTMLElement>('[data-scroller]')?.focus({ preventScroll: true });
  }, [active, inside]);

  const outside = !inside || exiting;
  const x = outside ? W + 40 : place.x;
  const y = top + (outside ? 0 : place.y);
  const open = place.mode === 'open';
  const spined = !narrow && (place.mode === 'spine' || place.mode === 'edge');

  return (
    <section
      ref={ref}
      aria-label={title}
      className="sheet"
      data-mode={place.mode}
      data-flat={narrow}
      style={
        {
          '--sink': sinkOf(place.sink),
          width: place.clip,
          height: H - top + 24,
          zIndex: 10 + pane.depth,
          transform: `translate3d(${x}px, ${y}px, 0)`,
        } as React.CSSProperties
      }
      onPointerDownCapture={() => open && !exiting && focusLayer(pane.depth)}
      onScrollCapture={markScrolled}
    >
      <div className="sheet-body" style={{ width: place.w, height: H - top }} inert={!open || exiting}>
        <Content
          pane={pane}
          depth={pane.depth}
          width={place.w}
          narrow={narrow}
          active={active}
          open={open && !exiting}
          overDock={!narrow && place.x < W / 2 + 141 && place.x + place.w > W / 2 - 141}
          tail={place.tail}
        />
      </div>
      <button type="button" className="spine" tabIndex={spined ? 0 : -1} aria-hidden={!spined} aria-label={title} onClick={() => focusLayer(pane.depth)}>
        {sounding ? (
          <span className="grid h-6 place-items-center">
            <Bars on />
          </span>
        ) : (
          mark && <Monogram name={mark.name} seed={mark.seed} size={24} />
        )}
        <span className="spine-title">{title}</span>
      </button>
    </section>
  );
}
