import { isTrace, trailLabel } from '@/data/trail';
import type { TrailEvent } from '@/data/types';
import { clockLabel, dayLabel } from '@/lib/time';
import { openSheet } from '@/state/desk';
import { cn } from '@/utils/cn';

/**
 * 叙事时间轴。
 * 黑点是你做过的事（收藏、对话），白点是无意间留下的（驻留、连读、夜读）。
 */
export function Trail({ events, depth, compact = false }: { events: TrailEvent[]; depth: number; compact?: boolean }) {
  const days: [string, TrailEvent[]][] = [];
  for (const e of [...events].sort((a, b) => b.at.getTime() - a.at.getTime())) {
    const label = dayLabel(e.at);
    const last = days[days.length - 1];
    if (last?.[0] === label) last[1].push(e);
    else days.push([label, [e]]);
  }

  return (
    <div className={compact ? 'space-y-10' : 'space-y-14'}>
      {days.map(([label, list]) => (
        <section key={label}>
          <h2 className="mb-6 text-[13px] font-medium text-ink-3">{label}</h2>
          <ol>
            {list.map((e, i) => (
              <li key={e.id} className={cn('relative pl-8', i < list.length - 1 && 'pb-9')}>
                {i < list.length - 1 && <span aria-hidden className="absolute bottom-[-2px] left-[4px] top-[24px] w-px bg-line" />}
                <span
                  aria-hidden
                  className={cn(
                    'absolute left-0 top-[8px] size-[9px] rounded-full',
                    isTrace(e.kind) ? 'border-[1.6px] border-ink' : 'bg-ink',
                  )}
                />
                <button
                  type="button"
                  className="group block w-full rounded-[8px] text-left"
                  onClick={() => e.article && openSheet(depth, { kind: 'article', id: e.article })}
                >
                  <span className="flex items-baseline justify-between gap-6">
                    <span className={cn('font-semibold leading-[1.6]', compact ? 'text-[15px]' : 'text-[16.5px]')}>
                      {e.title}
                      {trailLabel[e.kind] && <span className="font-normal text-ink-3"> · {trailLabel[e.kind]}</span>}
                    </span>
                    <span className="shrink-0 text-[12.5px] tabular-nums text-ink-3">{clockLabel(e.at)}</span>
                  </span>
                  <span className="mt-1 block pr-14 text-[14.5px] leading-[1.75] text-ink-2 transition-colors duration-300 group-hover:text-ink">
                    {e.kind === 'chat' ? `“${e.subtitle}”` : e.subtitle}
                  </span>
                </button>
              </li>
            ))}
          </ol>
        </section>
      ))}
    </div>
  );
}
