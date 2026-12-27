import { Rain } from '@/lib/rain';
import { createStore } from '@/lib/store';

export const audio = createStore({
  /** 正在听的那篇文章 */
  id: null as string | null,
  playing: false,
  time: 0,
  total: 0,
});

const rain = new Rain();
let clock = 0;
let last = 0;

function stopClock() {
  window.clearInterval(clock);
  clock = 0;
}

function startClock() {
  stopClock();
  last = performance.now();
  clock = window.setInterval(() => {
    const now = performance.now();
    const { time, total } = audio.get();
    const next = time + (now - last) / 1000;
    last = now;
    if (next >= total) {
      stopClock();
      rain.pause();
      audio.set({ playing: false, time: 0 });
      return;
    }
    rain.tick(next);
    audio.set({ time: next });
  }, 125);
}

export function togglePlay(id: string, total: number) {
  const now = audio.get();
  if (now.id !== id) audio.set({ id, total, time: 0, playing: false });
  if (audio.get().playing) {
    stopClock();
    rain.pause();
    audio.set({ playing: false });
  } else {
    audio.set({ playing: true });
    rain.play(audio.get().time);
    startClock();
  }
}

export function seek(id: string, total: number, time: number) {
  const t = Math.max(0, Math.min(total - 0.5, time));
  const now = audio.get();
  audio.set(now.id === id ? { time: t } : { id, total, time: t, playing: false });
  if (audio.get().playing) rain.tick(t, true);
}
