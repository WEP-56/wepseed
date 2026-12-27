import type { Block, WebPage } from './types';

const p = (o: string, t: string): Block => ({ k: 'p', o, t });
const h = (o: string, t: string): Block => ({ k: 'h', o, t });

/** 正文里的关联网页。内容节选自对应的真实页面，url 可直接在浏览器打开 */
export const webPages: Record<string, WebPage> = {
  swiss: {
    id: 'swiss',
    domain: 'en.wikipedia.org',
    url: 'https://en.wikipedia.org/wiki/International_Typographic_Style',
    lang: 'en',
    title: { o: 'International Typographic Style', t: '国际主义设计风格' },
    body: [
      p(
        'The International Typographic Style is a systemic approach to graphic design that emphasizes simplicity, clarity, readability, and objectivity.',
        '国际主义设计风格是一种系统化的平面设计方法，强调简洁、清晰、易读与客观。',
      ),
      p(
        'Hallmarks of the style are asymmetric layouts, use of a grid, sans-serif typefaces like Akzidenz-Grotesk and Helvetica, and flush left, ragged right text.',
        '它的标志是不对称的版式、网格、Akzidenz-Grotesk 与 Helvetica 这类无衬线字体，以及左对齐、右侧自然参差的文字。',
      ),
      p(
        'The style is also associated with a preference for photography in place of illustrations or drawings.',
        '它也偏爱用照片代替插画与手绘。',
      ),
      h('Characteristics of style', '风格特征'),
      p(
        'Each design begins with a mathematical grid, because a grid is the “most legible and harmonious means for structuring information.” Text is then applied, most often aligned flush left, ragged right.',
        '每一件设计都从数学网格开始，因为网格是“组织信息最清晰、最和谐的方式”。然后才是文字，通常左对齐，右侧自然参差。',
      ),
    ],
  },
  localfirst: {
    id: 'localfirst',
    domain: 'inkandswitch.com',
    url: 'https://www.inkandswitch.com/essay/local-first/',
    lang: 'en',
    title: {
      o: 'Local-first software: You own your data, in spite of the cloud',
      t: '本地优先软件：即使有云，数据仍归你所有',
    },
    byline: { o: 'Ink & Switch, 2019', t: 'Ink & Switch，2019' },
    body: [
      p(
        'We believe that data ownership and real-time collaboration are not at odds with each other.',
        '我们相信，数据的所有权与实时协作并不矛盾。',
      ),
      p(
        'We call this type of software local-first software, since it prioritizes the use of local storage and local networks over servers in remote datacenters.',
        '我们把这类软件称为本地优先软件，因为它优先使用本地存储与本地网络，而不是远处数据中心里的服务器。',
      ),
      h('Seven ideals for local-first software', '本地优先软件的七个理想'),
      {
        k: 'ol',
        items: [
          { o: 'No spinners: your work at your fingertips', t: '没有转圈：你的工作触手可及' },
          { o: 'Your work is not trapped on one device', t: '你的工作不会困在一台设备上' },
          { o: 'The network is optional', t: '网络是可选的' },
          { o: 'Seamless collaboration with your colleagues', t: '与同事无缝协作' },
          { o: 'The Long Now', t: '长久的当下' },
          { o: 'Security and privacy by default', t: '默认安全与隐私' },
          { o: 'You retain ultimate ownership and control', t: '最终的所有权与控制权在你手里' },
        ],
      },
    ],
  },
  opml: {
    id: 'opml',
    domain: 'opml.org',
    url: 'http://opml.org/spec2.opml',
    lang: 'en',
    title: { o: 'OPML 2.0 spec', t: 'OPML 2.0 规范' },
    byline: { o: 'Dave Winer', t: 'Dave Winer' },
    body: [
      h('Goals of the OPML format', '这个格式的目标'),
      p(
        'This document describes a format for storing outlines in XML 1.0 called Outline Processor Markup Language or OPML.',
        '本文描述一种用 XML 1.0 存储大纲的格式，名为大纲处理标记语言，即 OPML。',
      ),
      p(
        'OPML has also become popular as a format for exchanging subscription lists between feed readers and aggregators.',
        'OPML 也已成为订阅阅读器与聚合器之间交换订阅列表的常用格式。',
      ),
      { k: 'code', text: '<outline type="rss"\n  text="少数派"\n  xmlUrl="https://sspai.com/feed"/>' },
      h('What is an outline?', '什么是大纲'),
      p(
        'An outline is a tree, where each node contains a set of named attributes with string values.',
        '大纲是一棵树，每个节点都带有一组具名属性，属性值是字符串。',
      ),
    ],
  },
};
