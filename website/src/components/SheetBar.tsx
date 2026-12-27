import type { ReactNode } from 'react';
import { ChevronLeft, X } from 'lucide-react';
import { closeSheet } from '@/state/desk';
import { cn } from '@/utils/cn';

export type SheetProps = {
  depth: number;
  width: number;
  narrow: boolean;
  /** 焦点在这张纸上 */
  active: boolean;
  /** 纸是摊开的（而不是只露纸脊） */
  open: boolean;
  /** 纸的下缘会不会碰到底部胶囊 */
  overDock: boolean;
  /** 右缘被上一张纸压住的宽度 */
  tail: number;
};

export function IconButton({
  label,
  on,
  glass,
  onClick,
  children,
}: {
  label: string;
  on?: boolean;
  glass?: boolean;
  onClick: () => void;
  children: ReactNode;
}) {
  return (
    <button
      type="button"
      aria-label={label}
      aria-pressed={on}
      data-on={on}
      data-dense={glass}
      onClick={onClick}
      className={cn('icon-button', glass && 'glass')}
      style={glass ? { width: 38, height: 38 } : undefined}
    >
      {children}
    </button>
  );
}

/** 窄窗时是安卓端的返回按钮，宽窗时是一枚收起 */
export function SheetBar({ depth, narrow, tail, children }: { depth: number; narrow: boolean; tail: number; children?: ReactNode }) {
  if (narrow) {
    return (
      <div className="sheet-bar" data-bare="true" style={{ top: 'var(--safe-top)', height: 58, padding: '10px 12px 0' }}>
        <IconButton glass label="返回" onClick={() => closeSheet(depth)}>
          <ChevronLeft size={20} strokeWidth={2} />
        </IconButton>
        <div className="ml-auto flex items-center gap-2">{children}</div>
      </div>
    );
  }
  return (
    <div className="sheet-bar" style={{ paddingRight: 20 + tail }}>
      <div className="hush ml-auto flex items-center gap-0.5">
        {children}
        <IconButton label="收起" onClick={() => closeSheet(depth)}>
          <X size={18} strokeWidth={1.7} />
        </IconButton>
      </div>
    </div>
  );
}
