import type { Source } from './types';

/** 与 lib/data/mock/mock_data.dart 中的 MockData.sources 同名同序，末尾补两个 */
export const sources: Source[] = [
  { id: 's1', name: '少数派', domain: 'sspai.com' },
  { id: 's2', name: '爱范儿', domain: 'ifanr.com' },
  { id: 's3', name: 'The Verge', domain: 'theverge.com' },
  { id: 's4', name: 'Hacker News', domain: 'news.ycombinator.com' },
  { id: 's5', name: '设计癖', domain: 'shejipi.com' },
  { id: 's6', name: '晚点 LatePost', domain: 'latepost.com' },
  { id: 's7', name: '果壳', domain: 'guokr.com' },
  { id: 's8', name: 'V2EX', domain: 'v2ex.com' },
  { id: 's9', name: '小众软件', domain: 'appinn.com' },
  { id: 's10', name: '无人电台', domain: '播客' },
];
