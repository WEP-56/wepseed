import { useEffect, useRef, useState, type ReactNode } from 'react';
import { switchTheme, useDark } from '@/lib/theme';

/** 指针离窗口顶沿 FAR 以内开始浮现，到 NEAR 时完全浮现 */
const FAR = 84;
const NEAR = 22;

/** 右上角的窗口按钮。平时几乎看不见，指针靠近顶沿时才像显影一样浮出来 */
export function WindowControls({ onMinimize, onClose }: { onMinimize: () => void; onClose: () => void }) {
  const bar = useRef<HTMLDivElement>(null);
  const [full, setFull] = useState(false);
  const dark = useDark();

  useEffect(() => {
    const sync = () => setFull(!!document.fullscreenElement);
    document.addEventListener('fullscreenchange', sync);
    return () => document.removeEventListener('fullscreenchange', sync);
  }, []);

  useEffect(() => {
    let frame = 0;
    let y = FAR;
    let shown = '0';
    const paint = () => {
      frame = 0;
      const t = Math.max(0, Math.min(1, (FAR - y) / (FAR - NEAR)));
      const near = (t * t * (3 - 2 * t)).toFixed(2);
      if (near === shown) return;
      shown = near;
      bar.current?.style.setProperty('--near', near);
    };
    const track = (next: number) => {
      y = next;
      if (!frame) frame = requestAnimationFrame(paint);
    };
    const onMove = (e: PointerEvent) => {
      if (e.pointerType !== 'touch') track(e.clientY);
    };
    const onLeave = () => track(FAR);
    window.addEventListener('pointermove', onMove, { passive: true });
    document.documentElement.addEventListener('pointerleave', onLeave);
    return () => {
      window.removeEventListener('pointermove', onMove);
      document.documentElement.removeEventListener('pointerleave', onLeave);
      cancelAnimationFrame(frame);
    };
  }, []);

  const toggleFull = () => {
    if (document.fullscreenElement) void document.exitFullscreen();
    else void document.documentElement.requestFullscreen?.().catch(() => undefined);
  };

  return (
    <div ref={bar} className="controls pointer-coarse:hidden">
      <Control label={dark ? '切换到浅色' : '切换到深色'} onClick={() => switchTheme(!dark)}>
        <g className="half" data-dark={dark}>
          <circle cx="5" cy="5" r="4.25" />
          <path d="M5 .75a4.25 4.25 0 0 1 0 8.5z" fill="currentColor" stroke="none" />
        </g>
      </Control>
      <span className="w-1.5" />
      <Control label="最小化" onClick={onMinimize}>
        <path d="M.5 5.5h9" />
      </Control>
      <Control label={full ? '还原' : '最大化'} onClick={toggleFull}>
        {full ? (
          <>
            <rect x=".5" y="2.5" width="7" height="7" rx="1.4" />
            <path d="M2.5 2.4V2A1.5 1.5 0 0 1 4 .5h4A1.5 1.5 0 0 1 9.5 2v4A1.5 1.5 0 0 1 8 7.5h-.4" />
          </>
        ) : (
          <rect x=".5" y=".5" width="9" height="9" rx="1.6" />
        )}
      </Control>
      <Control label="关闭" onClick={onClose}>
        <path d="M.9 .9 9.1 9.1M9.1 .9 .9 9.1" />
      </Control>
    </div>
  );
}

function Control({ label, onClick, children }: { label: string; onClick: () => void; children: ReactNode }) {
  return (
    <button type="button" aria-label={label} onClick={onClick} className="control">
      <svg width="10" height="10" viewBox="0 0 10 10" fill="none" stroke="currentColor" strokeWidth="1" strokeLinecap="round">
        {children}
      </svg>
    </button>
  );
}
