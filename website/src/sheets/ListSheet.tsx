import type { ReactNode } from 'react';
import { Monogram, SourceRing } from '@/components/Monogram';
import { Phrases } from '@/components/Phrases';
import { SheetBar, type SheetProps } from '@/components/SheetBar';
import { Trail } from '@/components/Trail';
import { articleById, articles } from '@/data/articles';
import { netizenById } from '@/data/netizens';
import { isTrace } from '@/data/trail';
import { dayLabel } from '@/lib/time';
import { openSheet, type ListId } from '@/state/desk';
import { library } from '@/state/library';

export const listTitle: Record<ListId, string> = { bookmarks: '收藏', chats: '对话', traces: '痕迹', sources: '订阅源' };

export function ListSheet({ id, depth, narrow, tail }: SheetProps & { id: ListId }) {
  return (
    <>
      <div data-scroller tabIndex={-1} className="scroller absolute inset-0">
        <div style={{ padding: narrow ? 'calc(var(--safe-top) + 72px) 22px 60px' : '84px 36px 168px 40px' }}>
          <h2 className="text-[26px] font-bold leading-none tracking-[-0.02em]">{listTitle[id]}</h2>
          <div className="mt-9">
            {id === 'bookmarks' && <Saved depth={depth} />}
            {id === 'chats' && <Chats depth={depth} />}
            {id === 'traces' && <Traces depth={depth} />}
            {id === 'sources' && <Sources depth={depth} />}
          </div>
        </div>
      </div>
      <SheetBar depth={depth} narrow={narrow} tail={tail} />
    </>
  );
}

function Row({ onClick, children }: { onClick: () => void; children: ReactNode }) {
  return (
    <button
      type="button"
      onClick={onClick}
      className="-mx-3 flex w-[calc(100%+24px)] items-start gap-4 rounded-[14px] px-3 py-4 text-left transition-colors duration-300 hover:bg-wash"
    >
      {children}
    </button>
  );
}

const Empty = () => <p className="text-[15px] text-ink-3">还没有</p>;

function Saved({ depth }: { depth: number }) {
  const saved = library.use((s) => s.saved);
  const sources = library.use((s) => s.sources);
  const list = articles.filter((a) => saved.has(a.id));
  if (!list.length) return <Empty />;
  return (
    <div>
      {list.map((a) => (
        <Row key={a.id} onClick={() => openSheet(depth, { kind: 'article', id: a.id })}>
          <span className="min-w-0 flex-1">
            <span lang={a.lang} className="tight block text-[15.5px] font-semibold leading-[1.55] [text-wrap:balance]">
              <Phrases text={a.title.o} />
            </span>
            <span className="mt-1.5 block text-[12.5px] text-ink-3">{sources.find((s) => s.id === a.source)!.name}</span>
          </span>
          {a.cover && <img src={a.cover.src} alt="" className="size-[64px] shrink-0 rounded-[10px] object-cover" />}
        </Row>
      ))}
    </div>
  );
}

function Chats({ depth }: { depth: number }) {
  const trail = library.use((s) => s.trail);
  const list = trail.filter((e) => e.kind === 'chat');
  if (!list.length) return <Empty />;
  return (
    <div>
      {list.map((e) => {
        const who = netizenById.get(e.who!)!;
        return (
          <Row key={e.id} onClick={() => openSheet(depth, { kind: 'comments', id: e.article! })}>
            <Monogram name={who.name} size={34} className="mt-0.5" />
            <span className="min-w-0 flex-1">
              <span className="flex items-baseline justify-between gap-3">
                <span className="text-[14px] font-semibold">{who.name}</span>
                <span className="text-[12px] text-ink-3">{dayLabel(e.at)}</span>
              </span>
              <span className="mt-1 block text-[15px] leading-[1.7]">{e.subtitle}</span>
              <span lang={articleById.get(e.article!)!.lang} className="mt-1 block truncate text-[12.5px] text-ink-3">
                {articleById.get(e.article!)!.title.o}
              </span>
            </span>
          </Row>
        );
      })}
    </div>
  );
}

function Traces({ depth }: { depth: number }) {
  const trail = library.use((s) => s.trail);
  return <Trail events={trail.filter((e) => isTrace(e.kind))} depth={depth} compact />;
}

function Sources({ depth }: { depth: number }) {
  const sources = library.use((s) => s.sources);
  const read = library.use((s) => s.read);
  return (
    <div>
      {sources.map((s) => (
        <Row key={s.id} onClick={() => openSheet(depth, { kind: 'source', id: s.id })}>
          <SourceRing name={s.name} seed={s.id} size={36} unread={articles.some((a) => a.source === s.id && !read.has(a.id))} />
          <span className="min-w-0 self-center">
            <span className="block truncate text-[15px] font-semibold leading-[1.4]">{s.name}</span>
            <span className="block truncate text-[12.5px] text-ink-3">{s.domain}</span>
          </span>
        </Row>
      ))}
    </div>
  );
}
