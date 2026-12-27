const ease = (x: number) => (x < 0.5 ? 4 * x ** 3 : 1 - (-2 * x + 2) ** 3 / 2);

/** 缓缓滑到某处；中途只要用户动了滚轮就交还控制权 */
export function glide(el: HTMLElement, to: number, ms = 820) {
  const from = el.scrollTop;
  const goal = Math.max(0, Math.min(el.scrollHeight - el.clientHeight, to));
  if (Math.abs(goal - from) < 1) return;
  if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) {
    el.scrollTop = goal;
    return;
  }

  let alive = true;
  const stop = () => {
    alive = false;
    el.removeEventListener('wheel', stop);
    el.removeEventListener('touchstart', stop);
  };
  el.addEventListener('wheel', stop, { passive: true });
  el.addEventListener('touchstart', stop, { passive: true });

  const start = performance.now();
  const step = (now: number) => {
    if (!alive) return;
    const x = Math.min(1, (now - start) / ms);
    el.scrollTop = from + (goal - from) * ease(x);
    if (x < 1) requestAnimationFrame(step);
    else stop();
  };
  requestAnimationFrame(step);
}

/** 版面高度变化期间，让眼前这一段留在原地 */
export function holdPlace(scroller: HTMLElement, blocks: Iterable<HTMLElement>, ms = 720) {
  if (scroller.scrollTop < 8) return;
  const top = scroller.getBoundingClientRect().top;
  let anchor: HTMLElement | undefined;
  for (const block of blocks) {
    if (block.getBoundingClientRect().bottom > top + 110) {
      anchor = block;
      break;
    }
  }
  if (!anchor) return;
  const kept = anchor;
  const offset = kept.getBoundingClientRect().top - top;
  const start = performance.now();
  const step = () => {
    const drift = kept.getBoundingClientRect().top - scroller.getBoundingClientRect().top - offset;
    if (Math.abs(drift) > 0.5) scroller.scrollTop += drift;
    if (performance.now() - start < ms) requestAnimationFrame(step);
  };
  requestAnimationFrame(step);
}
