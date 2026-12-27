/** 移植自 lib/core/utils/time_labels.dart */

const pad = (n: number) => String(n).padStart(2, '0');
const startOfDay = (d: Date) => new Date(d.getFullYear(), d.getMonth(), d.getDate());
const WEEKDAYS = ['星期日', '星期一', '星期二', '星期三', '星期四', '星期五', '星期六'];

export const minutesAgo = (m: number) => new Date(Date.now() - m * 60_000);

/** days 天前的 HH:mm */
export function dayAt(days: number, hhmm: string) {
  const [h, m] = hhmm.split(':').map(Number);
  const d = startOfDay(new Date());
  d.setDate(d.getDate() - days);
  d.setHours(h, m);
  return d;
}

/** 今天早些时候；凌晨打开时不会滑到昨天去 */
export function earlierToday(m: number, order = 0) {
  const floor = startOfDay(new Date()).getTime() + (10 - order) * 60_000;
  return new Date(Math.min(Date.now(), Math.max(floor, Date.now() - m * 60_000)));
}

export function relativeTime(time: Date) {
  const min = Math.floor((Date.now() - time.getTime()) / 60_000);
  if (min < 1) return '刚刚';
  if (min < 60) return `${min} 分钟前`;
  const hours = Math.floor(min / 60);
  if (hours < 24) return `${hours} 小时前`;
  const days = Math.floor(hours / 24);
  if (days === 1) return '昨天';
  if (days < 7) return `${days} 天前`;
  return `${time.getMonth() + 1}月${time.getDate()}日`;
}

export function dayLabel(time: Date) {
  const diff = Math.round((startOfDay(new Date()).getTime() - startOfDay(time).getTime()) / 86_400_000);
  if (diff <= 0) return '今天';
  if (diff === 1) return '昨天';
  if (diff < 7) return WEEKDAYS[time.getDay()];
  return `${time.getMonth() + 1}月${time.getDate()}日`;
}

export const clockLabel = (t: Date) => `${pad(t.getHours())}:${pad(t.getMinutes())}`;

export const isToday = (t: Date) => startOfDay(t).getTime() === startOfDay(new Date()).getTime();

export function duration(seconds: number) {
  const s = Math.max(0, Math.floor(seconds));
  return `${pad(Math.floor(s / 60))}:${pad(s % 60)}`;
}
