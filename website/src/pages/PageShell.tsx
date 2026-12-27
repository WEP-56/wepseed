import type { ReactNode } from 'react';

export type PageProps = { W: number; H: number; narrow: boolean; inner: number };

/** 底层纸页的共同骨架：一个纯黑大标题，其余都是留白 */
export function PageShell({ title, narrow, inner, children }: { title: string; narrow: boolean; inner: number; children: ReactNode }) {
  return (
    <>
      <div data-scroller tabIndex={-1} className="scroller absolute inset-0">
        <div
          className="mx-auto"
          style={{ width: inner, paddingTop: narrow ? 'calc(var(--safe-top) + 24px)' : 60, paddingBottom: narrow ? 110 : 170 }}
        >
          <h1 className={narrow ? 'text-[32px] font-bold leading-none tracking-[-0.04em]' : 'text-[64px] font-bold leading-none tracking-[-0.055em]'}>
            {title}
          </h1>
          {children}
        </div>
      </div>
      <div className="top-fade" />
    </>
  );
}
