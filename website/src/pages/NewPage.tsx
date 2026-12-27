import { HeroCard, Masonry } from '@/components/Cards';
import { SourceRing } from '@/components/Monogram';
import { articles } from '@/data/articles';
import { openSheet } from '@/state/desk';
import { library } from '@/state/library';
import { cn } from '@/utils/cn';
import { PageShell, type PageProps } from './PageShell';

const [first, ...rest] = articles;

export function NewPage({ H, narrow, inner }: PageProps) {
  return (
    <PageShell title="New" narrow={narrow} inner={inner}>
      <SourceWall narrow={narrow} />
      <div className={narrow ? 'mt-5' : 'mt-11'}>
        <HeroCard article={first} narrow={narrow} height={Math.round(Math.max(320, Math.min(430, H * 0.43)))} />
      </div>
      <div className={narrow ? 'mt-2.5' : 'mt-6'}>
        <Masonry items={rest} cols={!narrow && inner >= 900 ? 3 : 2} gap={narrow ? 10 : 24} depth={0} dense={narrow} />
      </div>
    </PageShell>
  );
}

function SourceWall({ narrow }: { narrow: boolean }) {
  const sources = library.use((s) => s.sources);
  const read = library.use((s) => s.read);

  return (
    <div
      className={cn(
        'flex',
        narrow ? 'scroller -mx-5 mt-6 gap-4 overflow-x-auto px-5 pb-1' : 'mt-10 flex-wrap gap-x-[44px] gap-y-7',
      )}
    >
      {sources.map((s) => {
        const unread = articles.some((a) => a.source === s.id && !read.has(a.id));
        return (
          <button
            key={s.id}
            type="button"
            aria-label={s.name}
            onClick={() => openSheet(0, { kind: 'source', id: s.id })}
            className="group flex shrink-0 flex-col items-center rounded-[16px] transition-transform duration-200 active:scale-[0.96]"
            style={{ width: narrow ? 58 : 67 }}
          >
            <SourceRing name={s.name} seed={s.id} size={narrow ? 48 : 58} unread={unread} />
            <span
              className={cn(
                'max-w-[92px] truncate whitespace-nowrap transition-colors duration-300 group-hover:text-ink',
                narrow ? 'mt-1.5 max-w-[62px] text-[10.5px]' : 'mt-2.5 text-[12px]',
                unread ? 'font-medium text-ink' : 'text-ink-3',
              )}
            >
              {s.name}
            </span>
          </button>
        );
      })}
    </div>
  );
}
