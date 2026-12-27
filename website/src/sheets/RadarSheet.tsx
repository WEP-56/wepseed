import { useState } from 'react';
import { SourceRing } from '@/components/Monogram';
import { SheetBar, type SheetProps } from '@/components/SheetBar';
import { radar, radarInstances } from '@/data/radar';
import type { RadarRoute } from '@/data/types';
import { library, subscribe, toast } from '@/state/library';
import { cn } from '@/utils/cn';

/** 安卓端的“实例 → 来源 → 参数 → 完成”，在这里收进一张纸：地址本身就是表单 */
export function RadarSheet({ id, depth, narrow, tail }: SheetProps & { id: string }) {
  const source = radar.find((r) => r.id === id)!;
  const [picked, setPicked] = useState(0);
  const [host, setHost] = useState(radarInstances[0]);
  const [values, setValues] = useState<Record<string, string>>({});
  const subscribed = library.use((s) => s.sources);

  const urlOf = (route: RadarRoute) =>
    `https://${host}${route.path.replace(/:([A-Za-z_]+)/g, (_, key: string) => encodeURIComponent(values[key]?.trim() ?? ''))}`;

  return (
    <>
      <div data-scroller tabIndex={-1} className="scroller absolute inset-0">
        <div style={{ padding: narrow ? 'calc(var(--safe-top) + 76px) 22px 60px' : '88px 44px 168px' }}>
          <header className="flex items-center gap-5">
            <SourceRing name={source.name} seed={source.id} size={60} />
            <div className="min-w-0">
              <h2 className="tight text-[28px] font-bold leading-[1.2] tracking-[-0.025em]">{source.name}</h2>
              <p className="mt-1 truncate text-[13.5px] text-ink-3">{source.blurb || source.site}</p>
            </div>
          </header>

          <div className="mt-10">
            {source.routes.map((route, i) => {
              const open = picked === i;
              const url = urlOf(route);
              const ready = route.params.every((p) => values[p.key]?.trim());
              const has = subscribed.some((s) => s.id === url);
              return (
                <div key={route.path} className="border-t border-hair">
                  <button type="button" aria-expanded={open} onClick={() => setPicked(i)} className="flex w-full items-center gap-4 py-[18px] text-left">
                    <span className={cn('size-[9px] rounded-full border-[1.6px] transition-colors duration-300', open ? 'border-ink bg-ink' : 'border-ring')} />
                    <span className={cn('text-[15.5px] transition-colors duration-300', open ? 'font-semibold' : 'text-ink-2')}>{route.name}</span>
                  </button>
                  <div className="fold" data-open={open}>
                    <div className="pl-[25px]">
                      <div className="flex flex-wrap items-center gap-y-2 text-[14px] leading-[30px] text-ink-2">
                        <select
                          value={host}
                          aria-label="实例"
                          onChange={(e) => setHost(e.target.value)}
                          className="cursor-pointer appearance-none bg-transparent text-ink underline decoration-ink-3 decoration-1 underline-offset-[5px] outline-none [field-sizing:content]"
                          style={{ maxWidth: `${host.length * 0.95 + 0.5}ch` }}
                        >
                          {radarInstances.map((h) => (
                            <option key={h} value={h}>
                              {h}
                            </option>
                          ))}
                        </select>
                        {route.path.split(/(:[A-Za-z_]+)/).map((part, n) => {
                          if (!part.startsWith(':')) return <span key={n}>{part}</span>;
                          const param = route.params.find((p) => p.key === part.slice(1))!;
                          const value = values[param.key] ?? '';
                          return (
                            <input
                              key={n}
                              value={value}
                              spellCheck={false}
                              aria-label={param.hint || param.key}
                              placeholder={param.eg.length > 18 ? param.key : param.eg || param.key}
                              onChange={(e) => setValues((v) => ({ ...v, [param.key]: e.target.value }))}
                              className="rounded-[8px] bg-wash px-2 text-ink outline-none placeholder:text-ink-3"
                              style={{ width: `${Math.max(7, (value || param.eg.slice(0, 18) || param.key).length + 2.5)}ch` }}
                            />
                          );
                        })}
                      </div>
                      {route.params.some((p) => p.hint) && (
                        <p className="mt-2 text-[13px] leading-[1.7] text-ink-3">{route.params.find((p) => p.hint)!.hint}</p>
                      )}
                      <button
                        type="button"
                        disabled={!ready || has}
                        onClick={() => {
                          subscribe({ id: url, name: `${source.name} ${route.name}`, domain: host });
                          toast('已添加订阅');
                        }}
                        className="mb-6 mt-5 h-[42px] rounded-[12px] bg-solid px-6 text-[13.5px] font-semibold text-on-solid transition-opacity duration-300 disabled:cursor-default disabled:opacity-20"
                      >
                        {has ? '已订阅' : '添加订阅'}
                      </button>
                    </div>
                  </div>
                </div>
              );
            })}
          </div>
        </div>
      </div>
      <SheetBar depth={depth} narrow={narrow} tail={tail} />
    </>
  );
}
