import { Masonry } from '@/components/Cards';
import { SourceRing } from '@/components/Monogram';
import { SheetBar, type SheetProps } from '@/components/SheetBar';
import { articles } from '@/data/articles';
import { library } from '@/state/library';

export function SourceSheet({ id, depth, narrow, tail }: SheetProps & { id: string }) {
  const source = library.use((s) => s.sources.find((x) => x.id === id)!);
  const own = articles.filter((a) => a.source === id);
  const unread = library.use((s) => own.some((a) => !s.read.has(a.id)));

  return (
    <>
      <div data-scroller tabIndex={-1} className="scroller absolute inset-0">
        <div style={{ padding: narrow ? 'calc(var(--safe-top) + 76px) 16px 60px' : '88px 56px 168px' }}>
          <header className="flex items-center gap-6">
            <SourceRing name={source.name} seed={source.id} size={narrow ? 60 : 72} unread={unread} />
            <div>
              <h2 className="tight text-[32px] font-bold leading-[1.2] tracking-[-0.025em]">{source.name}</h2>
              <p className="mt-1.5 text-[13.5px] text-ink-3">{source.domain}</p>
            </div>
          </header>
          <div className="mt-12">
            {own.length ? (
              <Masonry items={own} cols={own.length > 1 ? 2 : 1} gap={narrow ? 10 : 20} depth={depth} dense={narrow} own />
            ) : (
              <p className="text-[15px] text-ink-3">暂无文章</p>
            )}
          </div>
        </div>
      </div>
      <SheetBar depth={depth} narrow={narrow} tail={tail} />
    </>
  );
}
