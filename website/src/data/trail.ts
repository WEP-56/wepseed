import { dayAt, earlierToday } from '@/lib/time';
import type { TrailEvent, TrailKind } from './types';

/** 文案句式来自 drift_warm_event_repository.dart 与 article_detail_page.dart */
export const initialTrail: TrailEvent[] = [
  {
    id: 't1',
    kind: 'chat',
    at: earlierToday(27, 0),
    title: '和辣评姐聊了《把信息流做成杂志》',
    subtitle: '那你清的不是未读，是愧疚。',
    article: 'a1',
    who: 'n_spicy',
  },
  {
    id: 't2',
    kind: 'bookmark',
    at: earlierToday(74, 1),
    title: '收藏了 The Verge',
    subtitle: 'AI companions are quietly becoming the new browser tabs',
    article: 'a2',
  },
  {
    id: 't3',
    kind: 'binge',
    at: earlierToday(140, 2),
    title: '今天读得有点停不下来',
    subtitle: '已经打开 11 篇文章',
    article: 'a4',
  },
  {
    id: 't4',
    kind: 'dwell',
    at: earlierToday(205, 3),
    title: '在小众软件停了一会儿',
    subtitle: '给桌面留一块什么都不放的地方',
    article: 'a13',
  },
  {
    id: 't5',
    kind: 'bookmark',
    at: dayAt(1, '22:31'),
    title: '收藏了少数派',
    subtitle: 'OPML 仍是最浪漫的数据自由',
    article: 'a9',
  },
  {
    id: 't6',
    kind: 'streak',
    at: dayAt(1, '21:52'),
    title: '连续 3 天读少数派',
    subtitle: 'OPML 仍是最浪漫的数据自由',
    article: 'a9',
  },
  {
    id: 't7',
    kind: 'nightOwl',
    at: dayAt(1, '01:14'),
    title: '夜深了，还在读',
    subtitle: '夜间模式不该只是反色',
    article: 'a11',
  },
  {
    id: 't8',
    kind: 'chat',
    at: dayAt(3, '23:06'),
    title: '和冷淡叔聊了一篇 Hacker News',
    subtitle: '挺好。',
    article: 'a3',
    who: 'n_cool',
  },
  {
    id: 't9',
    kind: 'dwell',
    at: dayAt(3, '22:40'),
    title: '在无人电台停了一会儿',
    subtitle: '雨落在屋檐上：一期没有人说话的播客',
    article: 'a14',
  },
];

export const trailLabel: Record<TrailKind, string> = {
  bookmark: '',
  chat: '',
  dwell: '驻留',
  binge: '连读',
  streak: '',
  nightOwl: '夜读',
};

export const isTrace = (k: TrailKind) => k !== 'bookmark' && k !== 'chat';
