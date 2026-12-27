import { useMemo } from 'react';
import { Pause, Play } from 'lucide-react';
import type { Article } from '@/data/types';
import { loudness } from '@/lib/rain';
import { duration } from '@/lib/time';
import { audio, seek, togglePlay } from '@/state/audio';

/**
 * 收听态。
 * 时间轴就是横过来的刻度标尺：线的长短是那一刻的响度，走过的地方留下墨色。
 */
export function Player({ article, width }: { article: Article; width: number }) {
  const total = article.audio!.seconds;
  const playing = audio.use((s) => s.id === article.id && s.playing);
  const time = audio.use((s) => (s.id === article.id ? s.time : 0));

  const count = Math.max(40, Math.floor((width - 80) / 7));
  const ticks = useMemo(
    () =>
      Array.from({ length: count }, (_, i) => {
        const t = ((i + 0.5) / count) * total;
        const grain = 0.84 + 0.32 * Math.abs(Math.sin(i * 12.9898) * 43758.5453 % 1);
        return 4 + loudness(t) * 38 * grain;
      }),
    [count, total],
  );

  const scrub = (e: React.PointerEvent<HTMLDivElement>) => {
    const box = e.currentTarget.getBoundingClientRect();
    seek(article.id, total, ((e.clientX - box.left) / box.width) * total);
  };

  return (
    <div className="flex items-center gap-6">
      <button
        type="button"
        aria-label={playing ? '暂停' : '播放'}
        onClick={() => togglePlay(article.id, total)}
        className="grid size-14 shrink-0 place-items-center rounded-full bg-solid text-on-solid transition-transform duration-200 active:scale-95"
      >
        {playing ? (
          <Pause size={20} fill="currentColor" strokeWidth={0} />
        ) : (
          <Play size={20} fill="currentColor" strokeWidth={0} className="translate-x-[1.5px]" />
        )}
      </button>

      <div className="min-w-0 flex-1 pt-[18px]">
        <div
          role="slider"
          tabIndex={0}
          aria-label="进度"
          aria-valuemin={0}
          aria-valuemax={total}
          aria-valuenow={Math.round(time)}
          aria-valuetext={duration(time)}
          className="flex h-12 cursor-pointer touch-none items-center justify-between"
          onPointerDown={(e) => {
            e.currentTarget.setPointerCapture(e.pointerId);
            scrub(e);
          }}
          onPointerMove={(e) => {
            if (e.currentTarget.hasPointerCapture(e.pointerId)) scrub(e);
          }}
          onKeyDown={(e) => {
            const step = e.key === 'ArrowRight' ? 15 : e.key === 'ArrowLeft' ? -15 : 0;
            if (!step) return;
            e.preventDefault();
            e.stopPropagation();
            seek(article.id, total, time + step);
          }}
        >
          {ticks.map((height, i) => {
            const at = (time / total) * count;
            const here = i <= at && at < i + 1 && time > 0;
            return (
              <span
                key={i}
                className="w-[2px] rounded-full bg-ink transition-[opacity,height] duration-500"
                style={{ height: here ? Math.max(height, 26) : height, opacity: i + 0.5 <= at || here ? 0.9 : 0.18 }}
              />
            );
          })}
        </div>
        <div className="mt-1 flex justify-between text-[12px] tabular-nums text-ink-3">
          <span>{duration(time)}</span>
          <span>{duration(total)}</span>
        </div>
      </div>
    </div>
  );
}
