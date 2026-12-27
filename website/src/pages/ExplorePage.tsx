import { useState } from 'react';
import { Search } from 'lucide-react';
import { SourceRing } from '@/components/Monogram';
import { radar } from '@/data/radar';
import { openSheet } from '@/state/desk';
import { PageShell, type PageProps } from './PageShell';

export function ExplorePage({ narrow, inner }: PageProps) {
  const [query, setQuery] = useState('');
  const q = query.trim().toLowerCase();
  const list = radar.filter((s) => !q || `${s.name} ${s.id} ${s.blurb}`.toLowerCase().includes(q));
  const cols = narrow ? 1 : inner >= 900 ? 3 : 2;

  return (
    <PageShell title="Explore" narrow={narrow} inner={inner}>
      <label className={`flex h-[46px] max-w-[420px] items-center gap-3 rounded-[12px] bg-wash px-4 ${narrow ? 'mt-7' : 'mt-11'}`}>
        <Search size={17} strokeWidth={1.8} className="text-ink-3" />
        <input
          value={query}
          onChange={(e) => setQuery(e.target.value)}
          aria-label="搜索来源"
          placeholder="搜索"
          spellCheck={false}
          className="min-w-0 flex-1 bg-transparent text-[14.5px] outline-none placeholder:text-ink-3"
        />
      </label>
      <div
        className={`grid ${narrow ? 'mt-6' : 'mt-12 gap-x-12 gap-y-3'}`}
        style={{ gridTemplateColumns: `repeat(${cols}, minmax(0, 1fr))` }}
      >
        {list.map((s) => (
          <button
            key={s.id}
            type="button"
            onClick={() => openSheet(0, { kind: 'radar', id: s.id })}
            className="group flex items-center gap-4 rounded-[14px] py-3 text-left"
          >
            <SourceRing name={s.name} seed={s.id} size={42} />
            <span className="min-w-0">
              <span className="block truncate text-[15.5px] font-semibold leading-[1.45]">{s.name}</span>
              <span className="block truncate text-[13px] leading-[1.5] text-ink-3 transition-colors duration-300 group-hover:text-ink-2">
                {s.blurb || s.site}
              </span>
            </span>
          </button>
        ))}
      </div>
    </PageShell>
  );
}
