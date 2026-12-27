import { useMemo } from 'react';
import { Play } from 'lucide-react';
import type { Article } from '@/data/types';
import { duration, minutesAgo, relativeTime } from '@/lib/time';
import { openSheet } from '@/state/desk';
import { library } from '@/state/library';
import { cn } from '@/utils/cn';
import { Phrases } from './Phrases';

const useSourceName = (id: string) => library.use((s) => s.sources.find((x) => x.id === id)!.name);
const useRead = (id: string) => library.use((s) => s.read.has(id));

/** 首条：纯黑反白 */
export function HeroCard({ article, narrow, height }: { article: Article; narrow: boolean; height: number }) {
  const source = useSourceName(article.source);
  const read = useRead(article.id);
  const open = () => openSheet(0, { kind: 'article', id: article.id });
  const time = relativeTime(minutesAgo(article.minutesAgo));

  if (narrow) {
    return (
      <button
        type="button"
        onClick={open}
        className="hero relative block h-[176px] w-full overflow-hidden rounded-[16px] text-left"
        data-read={read}
        style={{ background: 'var(--hero)' }}
      >
        <img src={article.cover!.src} alt="" className="absolute inset-0 size-full object-cover opacity-60" />
        <span className="absolute inset-0 bg-gradient-to-b from-black/15 to-black/70" />
        <span className="absolute inset-0 flex flex-col justify-between p-4">
          <span className="text-[11px] font-medium text-white/70">{source}</span>
          <span lang={article.lang} className="tight text-[18px] font-semibold leading-[1.36] text-white">
            <Phrases text={article.title.o} />
          </span>
        </span>
      </button>
    );
  }

  return (
    <button
      type="button"
      onClick={open}
      className="hero relative block w-full overflow-hidden rounded-[18px] text-left"
      data-read={read}
      style={{ background: 'var(--hero)', height }}
    >
      <span
        className="absolute inset-y-0 right-0 w-[66%] overflow-hidden"
        style={{
          maskImage: 'linear-gradient(90deg, transparent, #000 38%)',
          WebkitMaskImage: 'linear-gradient(90deg, transparent, #000 38%)',
        }}
      >
        <img src={article.cover!.src} alt="" className="size-full object-cover object-[50%_42%]" />
      </span>
      <span className="absolute inset-0 flex flex-col justify-between p-10">
        <span className="flex gap-4 text-[13px] text-white/60">
          <span className="font-medium text-white/85">{source}</span>
          <span>{time}</span>
        </span>
        <span className="block max-w-[600px]">
          <span lang={article.lang} className="tight block text-[36px] font-semibold leading-[1.36] tracking-[-0.01em] text-white">
            <Phrases text={article.title.o} />
          </span>
          <span className="mt-5 block max-w-[480px] text-[15px] leading-[1.75] text-white/60 [text-wrap:balance]">{article.summary.o}</span>
        </span>
      </span>
    </button>
  );
}

function FeedCard({ article, depth, dense, tint, own }: { article: Article; depth: number; dense: boolean; tint: number; own: boolean }) {
  const source = useSourceName(article.source);
  const read = useRead(article.id);
  const open = () => openSheet(depth, { kind: 'article', id: article.id });
  const time = relativeTime(minutesAgo(article.minutesAgo));

  const title = (size: string) => (
    <span lang={article.lang} className={cn('tight block font-semibold tracking-[-0.01em] [text-wrap:balance]', size)}>
      <Phrases text={article.title.o} />
    </span>
  );

  if (!article.cover) {
    return (
      <button type="button" onClick={open} className="card" style={{ background: `var(--t${tint % 6})`, opacity: read ? 0.55 : 1 }}>
        <span className={cn('block', dense ? 'px-[13px] pb-[13px] pt-[14px]' : 'px-6 pb-6 pt-6')}>
          {!own && <span className={cn('block text-ink-3', dense ? 'mb-2.5 text-[11px]' : 'mb-4 text-[12.5px]')}>{source}</span>}
          <span className="block">
            {title(dense ? 'text-[15.5px] leading-[1.4]' : 'text-[20px] leading-[1.46]')}
          </span>
          <span
            lang={article.lang}
            className={cn('block text-ink-2', dense ? 'mt-2.5 text-[12px] leading-[1.6]' : 'mt-3 text-[14.5px] leading-[1.75]')}
          >
            {article.summary.o}
          </span>
          <span className={cn('block text-ink-3', dense ? 'mt-3 text-[11px]' : 'mt-6 text-[12.5px]')}>{time}</span>
        </span>
      </button>
    );
  }

  return (
    <button type="button" onClick={open} className="card" style={{ opacity: read ? 0.55 : 1 }}>
      <span className="relative block overflow-hidden" style={{ aspectRatio: article.cover.ratio }}>
        <img src={article.cover.src} alt="" loading="lazy" className="size-full object-cover" />
        {article.audio && (
          <span
            className={cn(
              'absolute grid place-items-center rounded-full bg-white/90 text-black',
              dense ? 'bottom-2.5 left-2.5 size-7' : 'bottom-4 left-4 size-10',
            )}
          >
            <Play size={dense ? 11 : 15} fill="currentColor" strokeWidth={0} className="translate-x-[1px]" />
          </span>
        )}
      </span>
      <span className={cn('block', dense ? 'px-[11px] pb-3 pt-[11px]' : 'px-6 pb-6 pt-5')}>
        {title(dense ? 'text-[13px] leading-[1.45]' : 'text-[17px] leading-[1.52]')}
        <span className={cn('block truncate text-ink-3', dense ? 'mt-2 text-[11px]' : 'mt-3.5 text-[12.5px]')}>
          {!own && `${source} · `}
          {time}
          {article.audio && ` · ${duration(article.audio.seconds)}`}
        </span>
      </span>
    </button>
  );
}

/** 列宽一致，间距一致，只让高度自由 */
export function Masonry({
  items,
  cols,
  gap,
  depth,
  dense,
  own = false,
}: {
  items: Article[];
  cols: number;
  gap: number;
  depth: number;
  dense: boolean;
  /** 在订阅源自己的纸页里，不再重复源名 */
  own?: boolean;
}) {
  const columns = useMemo(() => {
    const out = Array.from({ length: cols }, () => ({ height: 0, items: [] as { article: Article; tint: number }[] }));
    items.forEach((article, i) => {
      const shortest = out.reduce((a, b) => (b.height < a.height - 0.02 ? b : a));
      shortest.items.push({ article, tint: i });
      shortest.height += article.cover ? 1 / article.cover.ratio + 0.36 : 0.66;
    });
    return out;
  }, [items, cols]);

  return (
    <div className="flex items-start" style={{ gap }}>
      {columns.map((column, i) => (
        <div key={i} className="flex min-w-0 flex-1 flex-col" style={{ gap }}>
          {column.items.map(({ article, tint }) => (
            <FeedCard key={article.id} article={article} depth={depth} dense={dense} tint={tint} own={own} />
          ))}
        </div>
      ))}
    </div>
  );
}
