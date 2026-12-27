/** 移植自 lib/core/utils/monogram.dart：同一个 seed 在两端得到同一块底色 */

const PLATES = ['#262626', '#404040', '#525252', '#1F1F1F', '#333333', '#2A2A2A', '#3A3A3A', '#292929'];

export function monogram(name: string) {
  const first = Array.from(name.trim())[0];
  return first ? first.toUpperCase() : '·';
}

export function avatarPlate(seed: string) {
  let h = 0;
  for (let i = 0; i < seed.length; i++) h = (h * 31 + seed.charCodeAt(i)) & 0x7fffffff;
  return PLATES[h % PLATES.length];
}
