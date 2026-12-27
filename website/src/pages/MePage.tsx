import { Monogram } from '@/components/Monogram';
import { Trail } from '@/components/Trail';
import { netizens } from '@/data/netizens';
import { isTrace } from '@/data/trail';
import { openSheet, type ListId } from '@/state/desk';
import { library } from '@/state/library';
import { PageShell, type PageProps } from './PageShell';

export function MePage({ narrow, inner }: PageProps) {
  const trail = library.use((s) => s.trail);
  const saved = library.use((s) => s.saved.size);
  const { name, muted } = library.use((s) => s.prefs);

  const numbers: [ListId, string, number][] = [
    ['bookmarks', '收藏', saved],
    ['chats', '对话', trail.filter((e) => e.kind === 'chat').length],
    ['traces', '痕迹', trail.filter((e) => isTrace(e.kind)).length],
  ];
  const wide = !narrow && inner >= 860;

  return (
    <PageShell title="ME" narrow={narrow} inner={inner}>
      <div className={wide ? 'mt-14 grid grid-cols-[320px_minmax(0,600px)] justify-between' : narrow ? 'mt-6' : 'mt-12'}>
        <aside className={wide ? 'sticky top-[72px] self-start' : 'max-w-[480px]'}>
          <div className="flex items-center gap-4 rounded-[16px] border-[0.5px] border-line bg-card p-5">
            <Monogram name={name} seed="me" size={56} />
            <div className="min-w-0">
              <p className="truncate text-[19px] font-bold leading-[1.35] tracking-[-0.01em]">{name}</p>
              <p className="mt-0.5 text-[13px] text-ink-3">网友 {netizens.length - muted.length} 位</p>
            </div>
          </div>
          <div className="mt-3 grid grid-cols-3 gap-3">
            {numbers.map(([id, label, value]) => (
              <button
                key={id}
                type="button"
                onClick={() => openSheet(0, { kind: 'list', id })}
                className="card !rounded-[14px] py-4 !text-center"
              >
                <span className="block text-[22px] font-bold leading-[1.3] tracking-[-0.02em] tabular-nums">{value}</span>
                <span className="mt-0.5 block text-[12.5px] text-ink-3">{label}</span>
              </button>
            ))}
          </div>
        </aside>
        <div className={wide ? '' : narrow ? 'mt-9' : 'mt-16'}>
          <Trail events={trail} depth={0} compact={narrow} />
        </div>
      </div>
    </PageShell>
  );
}
