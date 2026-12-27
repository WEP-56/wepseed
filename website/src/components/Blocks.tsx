import { Fragment, type ReactNode } from 'react';
import type { Block, Comment, Lang, Pair } from '@/data/types';
import { netizenById } from '@/data/netizens';
import { webPages } from '@/data/web';
import { cn } from '@/utils/cn';
import { Monogram } from './Monogram';
import { Phrases } from './Phrases';

/** o 原文 · b 双语 · t 译文 */
export type Reading = 'o' | 'b' | 't';

const other = (lang: Lang): Lang => (lang === 'zh' ? 'en' : 'zh');

export function Fold({ open, children }: { open: boolean; children: ReactNode }) {
  return (
    <div className="fold" data-open={open}>
      <div>{children}</div>
    </div>
  );
}

const LINK = /\[\[([^|\]]+)\|([^\]]+)\]\]/g;

function inline(text: string, onLink?: (id: string) => void): ReactNode {
  const out: ReactNode[] = [];
  let last = 0;
  for (const m of text.matchAll(LINK)) {
    const [whole, label, id] = m;
    out.push(<Fragment key={`t${last}`}>{text.slice(last, m.index)}</Fragment>);
    out.push(
      <a
        key={m.index}
        href={webPages[id].url}
        target="_blank"
        rel="noreferrer"
        className="prose-link"
        onClick={(e) => {
          // Ctrl / ⌘ 点击时仍交给系统浏览器
          if (e.metaKey || e.ctrlKey || !onLink) return;
          e.preventDefault();
          onLink(id);
        }}
      >
        {label}
      </a>,
    );
    last = m.index + whole.length;
  }
  out.push(<Fragment key="end">{text.slice(last)}</Fragment>);
  return out;
}

/** 大小标题：双语时译名以小一号跟在下面，译文时直接换成译名 */
export function Heading({
  pair,
  lang,
  reading,
  as: Tag,
  className,
  small,
}: {
  pair: Pair;
  lang: Lang;
  reading: Reading;
  as: 'h1' | 'h2' | 'p';
  className: string;
  small: string;
}) {
  return (
    <>
      <Fold open={reading !== 't'}>
        <Tag lang={lang} className={className}>
          {Tag === 'p' ? pair.o : <Phrases text={pair.o} />}
        </Tag>
      </Fold>
      <Fold open={reading === 'b'}>
        <p lang={other(lang)} className={cn('text-ink-2', small)}>
          {pair.t}
        </p>
      </Fold>
      <Fold open={reading === 't'}>
        <Tag lang={other(lang)} className={className}>
          {Tag === 'p' ? pair.t : <Phrases text={pair.t} />}
        </Tag>
      </Fold>
    </>
  );
}

function Both({ pair, lang, reading, onLink }: { pair: Pair; lang: Lang; reading: Reading; onLink?: (id: string) => void }) {
  return (
    <>
      <Fold open={reading !== 't'}>
        <p lang={lang}>{inline(pair.o, onLink)}</p>
      </Fold>
      <Fold open={reading !== 'o'}>
        <p lang={other(lang)} className="reading-tr">
          {inline(pair.t, onLink)}
        </p>
      </Fold>
    </>
  );
}

export function Blocks({
  blocks,
  lang,
  reading,
  scale = 1,
  bleed = 0,
  onLink,
  marks,
  onMark,
  lit,
  cue,
}: {
  blocks: Block[];
  lang: Lang;
  reading: Reading;
  scale?: number;
  /** 插图伸出正文栏的量 */
  bleed?: number;
  onLink?: (id: string) => void;
  marks?: Map<number, Comment>;
  onMark?: (comment: Comment) => void;
  /** 被网友提到、需要轻轻托起的那一段 */
  lit?: number;
  cue?: { time: number; duration: (s: number) => string; onPick: (at: number) => void };
}) {
  const cueTimes = blocks.flatMap((b) => (b.k === 'cue' ? [b.at] : []));
  const nowAt = cue ? cueTimes.filter((at) => at <= cue.time + 0.05).pop() : undefined;

  return (
    <div className="reading" data-reading={reading} style={{ '--scale': scale } as React.CSSProperties}>
      {blocks.map((block, i) => {
        const mark = marks?.get(i);
        return (
          <div key={i} className="passage" data-passage data-kind={block.k} data-lit={lit === i}>
            {render(block)}
            {mark && onMark && (
              <button
                type="button"
                className="margin-mark"
                aria-label={`${netizenById.get(mark.by)!.name}：${mark.text}`}
                onClick={() => onMark(mark)}
              >
                <Monogram name={netizenById.get(mark.by)!.name} size={24} filled={lit === i} />
              </button>
            )}
          </div>
        );
      })}
    </div>
  );

  function render(block: Block) {
    switch (block.k) {
      case 'p':
        return <Both pair={block} lang={lang} reading={reading} onLink={onLink} />;
      case 'h':
        return (
          <div data-heading>
            <Heading
              as="h2"
              pair={block}
              lang={lang}
              reading={reading}
              className="tight text-[1.36em] font-bold leading-[1.4] tracking-[-0.015em]"
              small="pt-1 text-[0.88em] font-medium leading-[1.5]"
            />
          </div>
        );
      case 'q':
        return (
          <blockquote className="text-[1.42em] font-medium leading-[1.6] tracking-[-0.01em] [&_[lang=en]]:leading-[1.4] [&_.reading-tr]:text-[0.72em]">
            <Both pair={block} lang={lang} reading={reading} />
          </blockquote>
        );
      case 'ol':
        return (
          <ol className="space-y-[0.7em]">
            {block.items.map((item, n) => (
              <li key={n} className="grid grid-cols-[2em_1fr]">
                <span className="text-ink-3 tabular-nums">{n + 1}</span>
                <div>
                  <Both pair={item} lang={lang} reading={reading} />
                </div>
              </li>
            ))}
          </ol>
        );
      case 'code':
        return (
          <pre className="my-[1.8em] overflow-x-auto rounded-[12px] bg-wash px-5 py-4 text-[13px] leading-[1.75]">
            <code className="font-[ui-monospace,Consolas,'Cascadia_Mono',monospace]">{block.text}</code>
          </pre>
        );
      case 'img':
        return (
          <figure style={{ marginInline: -bleed }}>
            <img
              src={block.src}
              alt={block.cap?.o ?? ''}
              className="w-full rounded-[12px] object-cover"
              style={{ aspectRatio: block.ratio }}
            />
            {block.cap && (
              <figcaption className="mt-4 text-[13px] leading-[1.6] text-ink-3" style={{ paddingInline: bleed }}>
                <Fold open={reading !== 't'}>
                  <span lang={lang}>{block.cap.o}</span>
                </Fold>
                <Fold open={reading !== 'o'}>
                  <span lang={other(lang)}>{block.cap.t}</span>
                </Fold>
              </figcaption>
            )}
          </figure>
        );
      case 'cue':
        return (
          <button type="button" className="cue" data-now={cue !== undefined && nowAt === block.at} onClick={() => cue?.onPick(block.at)}>
            <span className="cue-time">{cue?.duration(block.at)}</span>
            <span>
              <Both pair={block} lang={lang} reading={reading} />
            </span>
          </button>
        );
    }
  }
}

const LABELS: [Reading, string][] = [
  ['o', '原文'],
  ['b', '双语'],
  ['t', '译文'],
];

export function ReadingToggle({ value, onChange }: { value: Reading; onChange: (r: Reading) => void }) {
  return (
    <div role="radiogroup" aria-label="译文" className="flex items-center">
      {LABELS.map(([key, label]) => (
        <button
          key={key}
          type="button"
          role="radio"
          aria-checked={value === key}
          onClick={() => onChange(key)}
          className={cn(
            'px-[7px] py-2 text-[12.5px] font-medium leading-none transition-colors duration-300',
            value === key ? 'text-ink' : 'text-ink-3 hover:text-ink-2',
          )}
        >
          {label}
        </button>
      ))}
    </div>
  );
}
