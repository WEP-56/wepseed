export type Lang = 'zh' | 'en';

/** o = 原文，t = 译文 */
export type Pair = { o: string; t: string };

export type Block =
  | ({ k: 'p' } & Pair)
  | ({ k: 'h' } & Pair)
  | ({ k: 'q' } & Pair)
  | ({ k: 'cue'; at: number } & Pair)
  | { k: 'ol'; items: Pair[] }
  | { k: 'code'; text: string }
  | { k: 'img'; src: string; ratio: number; cap?: Pair };

export type Source = { id: string; name: string; domain: string };

export type Article = {
  id: string;
  source: string;
  lang: Lang;
  title: Pair;
  summary: Pair;
  minutesAgo: number;
  cover?: { src: string; ratio: number };
  audio?: { seconds: number };
  body: Block[];
};

export type WebPage = {
  id: string;
  domain: string;
  url: string;
  lang: Lang;
  title: Pair;
  byline?: Pair;
  body: Block[];
};

export type Netizen = { id: string; name: string; style: string };

export type Comment = {
  id: string;
  article: string;
  /** 'me' 或网友 id */
  by: string;
  text: string;
  at: Date;
  parent?: string;
  /** 摘自正文的那一句，用来在正文页边落一个小圆标 */
  on?: string;
};

export type TrailKind = 'bookmark' | 'chat' | 'dwell' | 'binge' | 'streak' | 'nightOwl';

export type TrailEvent = {
  id: string;
  kind: TrailKind;
  at: Date;
  title: string;
  subtitle: string;
  article?: string;
  who?: string;
};

export type RadarRoute = {
  name: string;
  path: string;
  params: { key: string; hint: string; eg: string }[];
};

export type RadarSource = {
  id: string;
  name: string;
  site: string;
  blurb: string;
  routes: RadarRoute[];
};
