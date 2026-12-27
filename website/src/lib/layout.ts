/**
 * 书桌排版。
 *
 * 只有三种摆法：
 *   open   摊开在桌面中央
 *   spine  被上面的纸压住，左侧露出一道纸脊
 *   edge   被推到桌沿右侧，只留一道纸脊等着被拉回来
 *
 * 焦点纸页永远摊开；桌面还有余地时，先摊开它的上一张，再摊开它的下一张。
 */

export type SheetKind = 'article' | 'source' | 'comments' | 'web' | 'list' | 'radar';

export type Placement = {
  x: number;
  y: number;
  /** 纸页内容的实际宽度，叠放时不变，避免正文回流 */
  w: number;
  /** 露在外面的宽度 */
  clip: number;
  /** 右缘被上一张摊开的纸压住多少 */
  tail: number;
  /** 上面压着几层纸；压得越深，纸面越暗 */
  sink: number;
  mode: 'open' | 'spine' | 'edge' | 'under';
};

export type DeskPlan = {
  /** 底层纸页收成纸脊后的位置；null 表示它正摊开着 */
  base: { x: number; y: number; clip: number; sink: number } | null;
  sheets: Placement[];
};

export const SPINE = 48;
export const NARROW = 760;

/** 纸页上方露出的桌沿，也是窗口按钮所在的那一条 */
export const TOP = 24;
/** 底层纸页几乎铺满桌面，两侧只露一线桌板 */
export const SLIVER = 12;
/** 一叠纸最多摊到离窗边这么远 */
const GUTTER = 20;
/** 相邻两张摊开的纸，上面那张压住下面多少 */
const OVERLAP = 22;
/** 每往下一层，纸的上沿低多少 */
const STEP = 8;
/** 被压住的纸，右缘至少缩进上一张纸里这么多，不从另一侧冒出来 */
const TUCK = 40;

const clamp = (v: number, lo: number, hi: number) => Math.max(lo, Math.min(hi, v));

function idealWidth(kind: SheetKind, W: number) {
  switch (kind) {
    case 'article':
    case 'web':
      return clamp(W * 0.56, 680, 860);
    case 'source':
      return clamp(W * 0.5, 620, 760);
    case 'radar':
      return clamp(W * 0.4, 520, 600);
    default:
      return clamp(W * 0.32, 400, 500);
  }
}

export function layoutDesk(kinds: SheetKind[], focus: number, W: number): DeskPlan {
  const n = kinds.length;
  const widths = kinds.map((k) => Math.round(idealWidth(k, W)));

  // 窄窗：退化为单页压栈
  if (W < NARROW) {
    return {
      base: null,
      sheets: kinds.map((_, i) => {
        const level = i + 1;
        if (level === focus) return { x: 0, y: 0, w: W, clip: W, tail: 0, sink: 0, mode: 'open' };
        if (level < focus) return { x: Math.round(-W * 0.24), y: 0, w: W, clip: W, tail: 0, sink: 0, mode: 'under' };
        return { x: W + 24, y: 0, w: W, clip: W, tail: 0, sink: 0, mode: 'edge' };
      }),
    };
  }

  const onEdge = (i: number, w: number): Placement => ({
    x: W - SPINE * (n - i),
    y: STEP * (n - 1 - i),
    w,
    clip: w,
    tail: 0,
    sink: 0,
    mode: 'edge',
  });

  if (focus === 0) return { base: null, sheets: widths.map((w, i) => onEdge(i, w)) };

  const f = focus - 1;
  let lo = f;
  let hi = f;
  const room = (a: number, b: number) =>
    W - GUTTER * 2 - SPINE * (a + 1) - SPINE * (n - 1 - b) - (b < n - 1 ? 14 : 0);

  widths[f] = Math.min(widths[f], room(f, f));
  let total = widths[f];
  for (;;) {
    if (hi + 1 < n && total + widths[hi + 1] - OVERLAP <= room(lo, hi + 1)) {
      hi += 1;
      total += widths[hi] - OVERLAP;
    } else if (lo > 0 && total + widths[lo - 1] - OVERLAP <= room(lo - 1, hi)) {
      lo -= 1;
      total += widths[lo] - OVERLAP;
    } else break;
  }

  // 窄纸独占桌面时，稍微放宽一点
  if (lo === hi && total < 560) {
    widths[f] = Math.min(560, room(f, f));
    total = widths[f];
  }

  const min = GUTTER + SPINE * (lo + 1);
  const max = W - GUTTER - SPINE * (n - 1 - hi) - (hi < n - 1 ? 14 : 0) - total;
  const x0 = Math.round(clamp((W - total) / 2, min, Math.max(min, max)));

  const behind = (layers: number) => SPINE * layers + widths[lo] - TUCK;
  let cursor = x0;
  const sheets = widths.map((w, i): Placement => {
    if (i < lo) {
      const layers = lo - i;
      return { x: x0 - SPINE * layers, y: STEP * (hi - i), w, clip: Math.min(w, behind(layers)), tail: 0, sink: layers, mode: 'spine' };
    }
    if (i > hi) return onEdge(i, w);
    const x = cursor;
    cursor += w - OVERLAP;
    return { x, y: STEP * (hi - i), w, clip: w, tail: i < hi ? OVERLAP : 0, sink: 0, mode: 'open' };
  });

  const layers = lo + 1;
  return { base: { x: x0 - SPINE * layers, y: STEP * (hi + 1), clip: behind(layers), sink: layers }, sheets };
}
