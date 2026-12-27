import { useLayoutEffect, useSyncExternalStore } from 'react';
import { library, setPrefs } from '@/state/library';

const night = window.matchMedia('(prefers-color-scheme: dark)');
const watchNight = (fn: () => void) => {
  night.addEventListener('change', fn);
  return () => night.removeEventListener('change', fn);
};

/** 此刻实际生效的是不是深色（“跟随系统”也算进来） */
export function useDark() {
  const theme = library.use((s) => s.prefs.theme);
  const system = useSyncExternalStore(watchNight, () => night.matches);
  return theme === 'system' ? system : theme === 'dark';
}

export const switchTheme = (dark: boolean) => setPrefs({ theme: dark ? 'dark' : 'light' });

/** 换主题像调暗一盏灯：整张桌子一起淡过去，不会有哪一块先变 */
export function useTheme() {
  const dark = useDark();
  useLayoutEffect(() => {
    const root = document.documentElement;
    const next = dark ? 'dark' : 'light';
    document.querySelector('meta[name="theme-color"]')?.setAttribute('content', dark ? '#151516' : '#e9e9ea');
    if (root.dataset.theme === next) return;

    const paint = () => {
      root.dataset.theme = next;
    };
    const first = !root.dataset.theme;
    const calm = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    if (first || calm || !('startViewTransition' in document)) {
      paint();
      return;
    }
    root.dataset.switching = '';
    void document.startViewTransition(paint).finished.finally(() => delete root.dataset.switching);
  }, [dark]);
}
