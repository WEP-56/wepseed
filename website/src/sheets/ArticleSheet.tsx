import { useEffect, useMemo, useRef, useState } from 'react';
import { Bookmark, MessageCircle } from 'lucide-react';
import { Blocks, Heading, ReadingToggle, type Reading } from '@/components/Blocks';
import { Monogram } from '@/components/Monogram';
import { Ruler } from '@/components/Ruler';
import { IconButton, SheetBar, type SheetProps } from '@/components/SheetBar';
import { articleById } from '@/data/articles';
import { netizenById } from '@/data/netizens';
import type { Article, Comment } from '@/data/types';
import { holdPlace } from '@/lib/scroll';
import { duration, minutesAgo, relativeTime } from '@/lib/time';
import { audio, seek, togglePlay } from '@/state/audio';
import { closeSheet, desk, openSheet, openSource } from '@/state/desk';
import { library, logDwell, markRead, toggleSaved } from '@/state/library';
import { spotlight } from '@/state/spotlight';
import { cn } from '@/utils/cn';
import { Player } from './Listening';

/** 与安卓端一致：停留超过三分钟，才算停了一会儿 */
const DWELL = 180_000;

export function ArticleSheet({ id, depth, width, narrow, active, open, tail }: SheetProps & { id: string }) {
  const article = articleById.get(id)!;
  const source = library.use((s) => s.sources.find((x) => x.id === article.source)!);
  const saved = library.use((s) => s.saved.has(id));
  const scale = library.use((s) => s.prefs.scale);
  const muted = library.use((s) => s.prefs.muted);
  const comments = library.use((s) => s.comments);
  const talking = desk.use((s) => {
    const above = s.panes[depth];
    return above?.spec.kind === 'comments' && above.spec.id === id;
  });
  const lit = spotlight.use((s) => (s.article === id ? s.on : null));
  const playing = audio.use((s) => s.id === id && s.playing);
  const time = audio.use((s) => (s.id === id ? Math.floor(s.time) : 0));

  const [reading, setReading] = useState<Reading>('o');
  const scroller = useRef<HTMLDivElement>(null);
  const content = useRef<HTMLElement>(null);

  useEffect(() => markRead(id), [id]);
  useEffect(() => {
    if (!active) return;
    const timer = window.setTimeout(() => logDwell(id), DWELL);
    return () => window.clearTimeout(timer);
  }, [active, id]);

  const voices = useMemo(
    () => comments.filter((c) => c.article === id && c.by !== 'me' && !muted.includes(c.by)),
    [comments, muted, id],
  );
  const { marks, litIndex } = useMemo(() => {
    const find = (on: string) => article.body.findIndex((b) => 'o' in b && b.o.includes(on));
    const map = new Map<number, Comment>();
    for (const c of voices) {
      const i = c.on ? find(c.on) : -1;
      if (i >= 0 && !map.has(i)) map.set(i, c);
    }
    return { marks: map, litIndex: lit ? find(lit) : -1 };
  }, [voices, article, lit]);

  const headings = article.body.flatMap((b) => (b.k === 'h' ? [reading === 't' ? b.t : b.o] : []));

  const read = (next: Reading) => {
    if (scroller.current && content.current) {
      holdPlace(scroller.current, content.current.querySelectorAll<HTMLElement>('[data-passage]'));
    }
    setReading(next);
  };
  const talk = (at?: string) => openSheet(depth, { kind: 'comments', id, at });

  const pad = narrow ? 22 : Math.max(64, Math.round((width - 640) / 2));
  const measure = width - pad * 2;
  // 横图伸出正文栏的量，始终给左侧刻度让出位置
  const bleed = narrow ? 0 : Math.max(0, Math.min(28, pad - 56));
  const audioArticle = !!article.audio;

  return (
    <>
      <div ref={scroller} data-scroller tabIndex={-1} className="scroller absolute inset-0">
        {narrow && article.cover && <Cover article={article} narrow playing={playing} />}
        <article
          ref={content}
          data-listening={playing}
          style={
            {
              paddingInline: pad,
              paddingTop: narrow ? (article.cover ? 8 : 'calc(var(--safe-top) + 72px)') : 17,
              '--mark': `${-Math.min(42, pad - 28)}px`,
            } as React.CSSProperties
          }
        >
          <div className="flex h-[30px] items-center">
            <button
              type="button"
              onClick={() => openSource(depth, article.source)}
              className="group flex items-center gap-2.5 rounded-full"
            >
              <Monogram name={source.name} seed={source.id} size={28} />
              <span className="text-[13.5px] font-semibold">{source.name}</span>
            </button>
            <span className={cn('text-[12.5px] text-ink-3', narrow ? 'ml-auto' : 'ml-3')}>
              {relativeTime(minutesAgo(article.minutesAgo))}
            </span>
          </div>

          <header className={narrow ? 'mt-5' : 'mt-[72px]'}>
            <Heading
              as="h1"
              pair={article.title}
              lang={article.lang}
              reading={reading}
              className={cn(
                'tight font-bold tracking-[-0.02em]',
                narrow ? 'text-[26px] leading-[1.36]' : width > 760 ? 'text-[38px] leading-[1.34]' : 'text-[34px] leading-[1.34]',
              )}
              small={cn('font-medium leading-[1.6]', narrow ? 'pt-2 text-[16px]' : 'pt-3 text-[19px]')}
            />
            <Heading
              as="p"
              pair={article.summary}
              lang={article.lang}
              reading={reading}
              className={cn('font-normal text-ink-2', narrow ? 'pt-3.5 text-[15.5px] leading-[1.75]' : 'pt-5 text-[17px] leading-[1.85]')}
              small="pt-2 text-[15px] leading-[1.75]"
            />
          </header>

          {!narrow && article.cover && (
            <div className={audioArticle ? 'mb-11 mt-11' : 'mb-14 mt-12'}>
              <Cover article={article} narrow={false} playing={playing} bleed={bleed} />
            </div>
          )}
          {audioArticle && (
            <div className={narrow ? 'mb-9 mt-8' : 'mb-16'}>
              <Player article={article} width={measure} />
            </div>
          )}
          {!audioArticle && (narrow || !article.cover) && <hr className={cn('border-hair', narrow ? 'my-7' : 'mb-14 mt-12')} />}

          <Blocks
            blocks={article.body}
            lang={article.lang}
            reading={reading}
            scale={scale}
            bleed={bleed}
            onLink={(web) => openSheet(depth, { kind: 'web', id: web })}
            marks={narrow ? undefined : marks}
            onMark={(c) => talk(c.id)}
            lit={litIndex}
            cue={
              audioArticle
                ? {
                    time,
                    duration,
                    onPick: (at) => {
                      seek(id, article.audio!.seconds, at);
                      if (!audio.get().playing) togglePlay(id, article.audio!.seconds);
                    },
                  }
                : undefined
            }
          />

          {voices.length > 0 && <Voices comments={voices} onOpen={() => talk()} />}
        </article>
        <div style={{ height: narrow ? 72 : 168 }} />
      </div>

      {!narrow && <Ruler scroller={scroller} content={content} labels={headings} show={open} />}

      <SheetBar depth={depth} narrow={narrow} tail={tail}>
        <div data-dense={narrow} className={narrow ? 'glass flex h-[38px] items-center rounded-full px-2' : 'mr-3'}>
          <ReadingToggle value={reading} onChange={read} />
        </div>
        <IconButton glass={narrow} label={saved ? '取消收藏' : '收藏'} on={saved} onClick={() => toggleSaved(id)}>
          <Bookmark size={18} strokeWidth={1.7} fill={saved ? 'currentColor' : 'none'} />
        </IconButton>
        <IconButton glass={narrow} label="网友" on={talking} onClick={() => (talking ? closeSheet(depth + 1) : talk())}>
          <MessageCircle size={18} strokeWidth={1.7} fill={talking ? 'currentColor' : 'none'} />
        </IconButton>
      </SheetBar>
    </>
  );
}

function Cover({ article, narrow, playing, bleed = 0 }: { article: Article; narrow: boolean; playing: boolean; bleed?: number }) {
  const { src, ratio } = article.cover!;
  const image = <img src={src} alt="" className="cover-drift size-full object-cover" data-on={playing} />;

  if (narrow) {
    return (
      <div className="relative overflow-hidden" style={{ aspectRatio: Math.min(1.6, Math.max(0.9, ratio)) }}>
        {image}
        <div className="absolute inset-x-0 bottom-0 h-20" style={{ background: 'linear-gradient(transparent, var(--sheet))' }} />
      </div>
    );
  }
  // 竖图不撑满，右侧留白；横图略微伸出正文栏
  const tall = ratio < 1;
  // 收听时画面压低一些，让时间轴一打开就在视线里
  const shape = article.audio ? 2.05 : ratio;
  return (
    <div
      className="overflow-hidden rounded-[14px] bg-wash"
      style={tall ? { aspectRatio: shape, width: '64%' } : { aspectRatio: shape, marginInline: -bleed }}
    >
      {image}
    </div>
  );
}

/** 文末：几位网友已经坐在那里了 */
function Voices({ comments, onOpen }: { comments: Comment[]; onOpen: () => void }) {
  const people = [...new Set(comments.map((c) => c.by))].map((by) => netizenById.get(by)!);
  return (
    <button type="button" onClick={onOpen} aria-label="网友" className="group mt-20 flex w-full items-start gap-5 border-t border-hair pt-8 text-left">
      <span className="flex shrink-0 pt-0.5">
        {people.map((n, i) => (
          <span key={n.id} className="rounded-full border-2 border-[var(--sheet)]" style={{ marginLeft: i ? -7 : -2 }}>
            <Monogram name={n.name} size={28} />
          </span>
        ))}
      </span>
      <span className="pt-[3px] text-[15px] leading-[1.75] text-ink-2 transition-colors duration-300 group-hover:text-ink">
        {comments[0].text}
      </span>
    </button>
  );
}
