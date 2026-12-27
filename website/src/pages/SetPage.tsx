import type { ReactNode } from 'react';
import { ChevronRight, Minus, Plus } from 'lucide-react';
import { Monogram } from '@/components/Monogram';
import { netizens } from '@/data/netizens';
import { downloadOpml } from '@/lib/opml';
import { openSheet } from '@/state/desk';
import { library, setPrefs, toast } from '@/state/library';
import { cn } from '@/utils/cn';
import { PageShell, type PageProps } from './PageShell';

export function SetPage({ narrow, inner }: PageProps) {
  const prefs = library.use((s) => s.prefs);
  const sources = library.use((s) => s.sources);
  const two = !narrow && inner >= 860;

  return (
    <PageShell title="Set" narrow={narrow} inner={inner}>
      <div className={cn(narrow ? 'mt-8' : 'mt-14', two ? 'grid grid-cols-2 items-start gap-x-10' : 'max-w-[620px]')}>
        <div className="space-y-9">
          <Group title="常规">
            <Row label="我的形象">
              <input
                value={prefs.name}
                maxLength={12}
                aria-label="我的形象"
                onChange={(e) => setPrefs({ name: e.target.value })}
                onBlur={() => !prefs.name.trim() && setPrefs({ name: '旅人' })}
                className="w-[9em] bg-transparent text-right text-[14px] text-ink-2 outline-none focus:text-ink"
              />
              <Monogram name={prefs.name} seed="me" size={28} />
            </Row>
            <Row label="外观">
              <Choice
                value={prefs.theme}
                options={[
                  ['light', '浅色'],
                  ['dark', '深色'],
                  ['system', '跟随系统'],
                ]}
                onChange={(theme) => setPrefs({ theme })}
              />
            </Row>
            <Row label="阅读字号">
              <Step label="小一点" disabled={prefs.scale <= 0.9} onClick={() => setPrefs({ scale: +(prefs.scale - 0.05).toFixed(2) })}>
                <Minus size={14} strokeWidth={2} />
              </Step>
              <span className="w-[42px] text-center text-[14px] tabular-nums text-ink-2">{Math.round(prefs.scale * 100)}%</span>
              <Step label="大一点" disabled={prefs.scale >= 1.25} onClick={() => setPrefs({ scale: +(prefs.scale + 0.05).toFixed(2) })}>
                <Plus size={14} strokeWidth={2} />
              </Step>
            </Row>
          </Group>

          <Group title="网友">
            {netizens.map((n) => {
              const on = !prefs.muted.includes(n.id);
              return (
                <Row key={n.id} label={n.name} lead={<Monogram name={n.name} size={30} filled={on} />} note={n.style}>
                  <Toggle
                    label={n.name}
                    on={on}
                    onChange={() => setPrefs({ muted: on ? [...prefs.muted, n.id] : prefs.muted.filter((id) => id !== n.id) })}
                  />
                </Row>
              );
            })}
          </Group>
        </div>

        <div className={cn('space-y-9', !two && 'mt-9')}>
          <Group title="RSS">
            <Row label="订阅源" onClick={() => openSheet(0, { kind: 'list', id: 'sources' })}>
              <span className="text-[14px] tabular-nums text-ink-3">{sources.length}</span>
              <ChevronRight size={16} strokeWidth={1.8} className="text-ink-3" />
            </Row>
            <Row label="刷新频率">
              <Choice
                value={prefs.refresh}
                options={[
                  [15, '15 分钟'],
                  [30, '30 分钟'],
                  [60, '1 小时'],
                ]}
                onChange={(refresh) => setPrefs({ refresh })}
              />
            </Row>
            <Row label="Explore">
              <Toggle label="Explore" on={prefs.explore} onChange={() => setPrefs({ explore: !prefs.explore })} />
            </Row>
            <Row
              label="导出 OPML"
              onClick={() => {
                downloadOpml(sources);
                toast('OPML 已导出');
              }}
            >
              <ChevronRight size={16} strokeWidth={1.8} className="text-ink-3" />
            </Row>
          </Group>

          <Group title="关于">
            <Row label="版本">
              <span className="text-[14px] tabular-nums text-ink-3">0.0.10</span>
            </Row>
            <Row label="GitHub" onClick={() => window.open('https://github.com/WEP-56/wepseed', '_blank', 'noreferrer')}>
              <span className="text-[14px] text-ink-3">WEP-56/wepseed</span>
              <ChevronRight size={16} strokeWidth={1.8} className="text-ink-3" />
            </Row>
          </Group>
        </div>
      </div>
    </PageShell>
  );
}

function Group({ title, children }: { title: string; children: ReactNode }) {
  return (
    <section>
      <h2 className="mb-3 pl-1 text-[13px] font-medium text-ink-3">{title}</h2>
      <div className="divide-y divide-hair overflow-hidden rounded-[14px] border-[0.5px] border-line bg-card">{children}</div>
    </section>
  );
}

function Row({
  label,
  note,
  lead,
  onClick,
  children,
}: {
  label: string;
  note?: string;
  lead?: ReactNode;
  onClick?: () => void;
  children?: ReactNode;
}) {
  const body = (
    <>
      {lead}
      <span className="shrink-0 text-[14.5px] font-medium">{label}</span>
      {note && <span className="truncate text-[13px] text-ink-3">{note}</span>}
      <span className="ml-auto flex min-w-0 items-center gap-3">{children}</span>
    </>
  );
  const shape = 'flex min-h-[58px] w-full items-center gap-3.5 px-5 text-left';
  if (!onClick) return <div className={shape}>{body}</div>;
  return (
    <button type="button" onClick={onClick} className={cn(shape, 'transition-colors duration-300 hover:bg-wash')}>
      {body}
    </button>
  );
}

function Choice<T extends string | number>({ value, options, onChange }: { value: T; options: [T, string][]; onChange: (v: T) => void }) {
  return (
    <span role="radiogroup" className="-mr-2 flex">
      {options.map(([key, label]) => (
        <button
          key={key}
          type="button"
          role="radio"
          aria-checked={key === value}
          onClick={() => onChange(key)}
          className={cn(
            'px-2 py-2 text-[14px] transition-colors duration-300',
            key === value ? 'font-medium text-ink' : 'text-ink-3 hover:text-ink-2',
          )}
        >
          {label}
        </button>
      ))}
    </span>
  );
}

function Step({ label, disabled, onClick, children }: { label: string; disabled: boolean; onClick: () => void; children: ReactNode }) {
  return (
    <button
      type="button"
      aria-label={label}
      disabled={disabled}
      onClick={onClick}
      className="grid size-[30px] place-items-center rounded-full bg-wash text-ink transition-opacity duration-300 disabled:cursor-default disabled:opacity-30"
    >
      {children}
    </button>
  );
}

function Toggle({ label, on, onChange }: { label: string; on: boolean; onChange: () => void }) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={on}
      aria-label={label}
      onClick={onChange}
      className={cn('relative h-[26px] w-[44px] shrink-0 rounded-full transition-colors duration-300', on ? 'bg-solid' : 'bg-ring')}
    >
      <span
        className={cn(
          'absolute left-[3px] top-[3px] size-5 rounded-full transition-transform duration-300 ease-paper',
          on ? 'translate-x-[18px] bg-on-solid' : 'bg-white',
        )}
      />
    </button>
  );
}
