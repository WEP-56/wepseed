import { useLayoutEffect, useRef, useState } from 'react';
import { House, Search } from 'lucide-react';
import { audio } from '@/state/audio';
import { desk, openSheet, switchTab, type Tab } from '@/state/desk';
import { library } from '@/state/library';
import { Monogram } from './Monogram';

const NAMES: Record<Tab, string> = { new: 'New', me: 'ME', explore: 'Explore', set: 'Set' };
export const tabName = (t: Tab) => NAMES[t];

export function Bars({ on }: { on: boolean }) {
  return (
    <span className="bars" data-on={on} aria-hidden>
      <i />
      <i />
      <i />
      <i />
    </span>
  );
}

/** 安卓端用的 Icons.terrain：一高一低两座山 */
function Terrain() {
  return (
    <svg width="23" height="23" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
      <path d="M2.5 18 7.6 11.2l2.9 3.9" />
      <path d="M9.6 13.8 14.1 7l7.4 11h-19" />
    </svg>
  );
}

/** 底部的液态玻璃胶囊。宽窗写名字，窄窗回到安卓端的图标 */
export function Dock({ narrow, hidden }: { narrow: boolean; hidden: boolean }) {
  const tab = desk.use((s) => s.tab);
  const explore = library.use((s) => s.prefs.explore);
  const name = library.use((s) => s.prefs.name);
  const listening = audio.use((s) => (s.playing ? s.id : null));
  const onDesk = desk.use((s) => s.panes.some((p) => p.spec.kind === 'article' && p.spec.id === listening));

  const tabs = (Object.keys(NAMES) as Tab[]).filter((t) => t !== 'explore' || explore);
  const index = tabs.indexOf(tab);
  const nav = useRef<HTMLElement>(null);
  const before = useRef(index);
  const [drop, setDrop] = useState<{ left: number; right: number; forward: boolean } | null>(null);
  const away = listening && !onDesk;

  useLayoutEffect(() => {
    const el = nav.current;
    if (!el) return;
    const place = () => {
      const item = el.querySelector<HTMLElement>('[aria-current="page"]');
      if (!item) return;
      setDrop((old) => ({
        left: item.offsetLeft,
        right: el.clientWidth - item.offsetLeft - item.offsetWidth,
        forward: index === before.current ? (old?.forward ?? true) : index > before.current,
      }));
      before.current = index;
    };
    place();
    const watch = new ResizeObserver(place);
    watch.observe(el);
    return () => watch.disconnect();
  }, [index, tabs.length, narrow, away]);

  const icon = (t: Tab) => {
    if (t === 'new') return <Search size={21} strokeWidth={2} />;
    if (t === 'explore') return <Terrain />;
    if (t === 'set') return <House size={21} strokeWidth={1.8} />;
    return <Monogram name={name} size={23} filled={tab === 'me'} />;
  };

  // 水滴：前沿先到，后沿慢半拍
  const quick = 'cubic-bezier(.3,.9,.3,1)';
  const flow = drop?.forward
    ? `right 300ms ${quick}, left 520ms ${quick}`
    : `left 300ms ${quick}, right 520ms ${quick}`;

  return (
    <nav
      ref={nav}
      aria-label="主导航"
      className="dock glass hush"
      data-hidden={hidden}
      style={narrow ? { bottom: 14, width: `calc(100% - ${tabs.length > 3 ? 96 : 144}px)`, justifyContent: 'space-evenly' } : undefined}
    >
      {!narrow && drop && <span className="dock-drop" style={{ left: drop.left, right: drop.right, transition: flow }} />}
      {tabs.map((t) => (
        <button
          key={t}
          type="button"
          className="dock-item"
          style={narrow ? { padding: '0 12px' } : undefined}
          aria-current={t === tab ? 'page' : undefined}
          aria-label={NAMES[t]}
          onClick={() => switchTab(t)}
        >
          {narrow ? icon(t) : NAMES[t]}
        </button>
      ))}
      {away && (
        <button
          type="button"
          className="arrive relative z-[1] ml-1 grid h-9 place-items-center border-l border-hair px-4 text-ink"
          aria-label="回到正在听的"
          onClick={() => openSheet(0, { kind: 'article', id: listening })}
        >
          <Bars on />
        </button>
      )}
    </nav>
  );
}
