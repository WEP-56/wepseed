import { useRef, useState } from 'react';
import { ExternalLink } from 'lucide-react';
import { Blocks, Heading, ReadingToggle, type Reading } from '@/components/Blocks';
import { Ruler } from '@/components/Ruler';
import { IconButton, SheetBar, type SheetProps } from '@/components/SheetBar';
import { webPages } from '@/data/web';
import { holdPlace } from '@/lib/scroll';
import { library } from '@/state/library';
import { cn } from '@/utils/cn';

/** 正文里的链接不跳走，而是作为下一张纸摊在旁边 */
export function WebSheet({ id, depth, width, narrow, open, tail }: SheetProps & { id: string }) {
  const page = webPages[id];
  const scale = library.use((s) => s.prefs.scale);
  const [reading, setReading] = useState<Reading>('o');
  const scroller = useRef<HTMLDivElement>(null);
  const content = useRef<HTMLElement>(null);
  const pad = narrow ? 22 : Math.max(64, Math.round((width - 600) / 2));

  const read = (next: Reading) => {
    if (scroller.current && content.current) {
      holdPlace(scroller.current, content.current.querySelectorAll<HTMLElement>('[data-passage]'));
    }
    setReading(next);
  };

  return (
    <>
      <div ref={scroller} data-scroller tabIndex={-1} className="scroller absolute inset-0">
        <article ref={content} style={{ paddingInline: pad, paddingTop: narrow ? 'calc(var(--safe-top) + 72px)' : 17 }}>
          <div className="flex h-[30px] items-center text-[13px] text-ink-3">{page.domain}</div>
          <header className={narrow ? 'mt-4' : 'mt-[72px]'}>
            <Heading
              as="h1"
              pair={page.title}
              lang={page.lang}
              reading={reading}
              className={cn('tight font-bold tracking-[-0.025em]', narrow ? 'text-[26px] leading-[1.3]' : 'text-[36px] leading-[1.25]')}
              small="pt-3 text-[18px] font-medium leading-[1.6]"
            />
            {page.byline && <p className="mt-5 text-[14px] text-ink-2">{reading === 't' ? page.byline.t : page.byline.o}</p>}
          </header>
          <hr className={cn('border-hair', narrow ? 'my-7' : 'my-12')} />
          <Blocks blocks={page.body} lang={page.lang} reading={reading} scale={scale} />
        </article>
        <div style={{ height: narrow ? 72 : 168 }} />
      </div>

      {!narrow && (
        <Ruler
          scroller={scroller}
          content={content}
          labels={page.body.flatMap((b) => (b.k === 'h' ? [reading === 't' ? b.t : b.o] : []))}
          show={open}
        />
      )}

      <SheetBar depth={depth} narrow={narrow} tail={tail}>
        <div data-dense={narrow} className={narrow ? 'glass flex h-[38px] items-center rounded-full px-2' : 'mr-3'}>
          <ReadingToggle value={reading} onChange={read} />
        </div>
        <IconButton glass={narrow} label="在浏览器打开" onClick={() => window.open(page.url, '_blank', 'noreferrer')}>
          <ExternalLink size={17} strokeWidth={1.7} />
        </IconButton>
      </SheetBar>
    </>
  );
}
