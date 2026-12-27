import birdsWire from '@/assets/img/birds-wire.webp';
import cardCatalog from '@/assets/img/card-catalog.webp';
import frostedGlass from '@/assets/img/frosted-glass.webp';
import openMagazine from '@/assets/img/open-magazine.webp';
import rainEaves from '@/assets/img/rain-eaves.webp';
import snowTrail from '@/assets/img/snow-trail.webp';
import stepsShadow from '@/assets/img/steps-shadow.webp';
import thinIce from '@/assets/img/thin-ice.webp';
import threeBlocks from '@/assets/img/three-blocks.webp';
import twoChairs from '@/assets/img/two-chairs.webp';
import windowReader from '@/assets/img/window-reader.webp';
import type { Article, Block } from './types';

const p = (o: string, t: string): Block => ({ k: 'p', o, t });
const h = (o: string, t: string): Block => ({ k: 'h', o, t });
const q = (o: string, t: string): Block => ({ k: 'q', o, t });
const cue = (at: number, o: string, t: string): Block => ({ k: 'cue', at, o, t });

const HOUR = 60;
const DAY = 24 * HOUR;

export const articles: Article[] = [
  {
    id: 'a1',
    source: 's1',
    lang: 'zh',
    title: {
      o: '把信息流做成杂志：为什么你的阅读器不该像邮箱',
      t: 'Make the feed a magazine: why your reader shouldn’t look like an inbox',
    },
    summary: {
      o: '订阅不等于堆积。当 RSS 开始学习杂志的节奏，阅读会重新变得诱人。',
      t: 'Subscribing isn’t stockpiling. When RSS learns the rhythm of a magazine, reading becomes tempting again.',
    },
    minutesAgo: 42,
    cover: { src: windowReader, ratio: 1.5 },
    body: [
      p(
        '很长一段时间里，RSS 阅读器长得像邮箱：未读角标、列表、标记已读。高效，但冷。',
        'For a long time, RSS readers looked like email: unread badges, a list, mark as read. Efficient, but cold.',
      ),
      h('收件箱的语气', 'The tone of an inbox'),
      p(
        '邮箱是别人写给你的待办。每一行都在等一个动作：回复、归档、删除。把文章放进同样的格子里，它们也会染上同样的语气，好像不处理就欠了谁。',
        'An inbox is a to-do list written by other people. Every row waits for an action: reply, archive, delete. Put articles into the same grid and they pick up the same tone, as if leaving one unread means you owe somebody.',
      ),
      p(
        '我数过自己最忙的那一周：未读 1,204 篇，打开 31 篇，读完 4 篇。剩下的时间，全花在了把数字清零上。',
        'I once counted my busiest week: 1,204 unread, 31 opened, 4 finished. The rest of the time went into bringing a number back to zero.',
      ),
      h('杂志的节奏', 'The rhythm of a magazine'),
      p(
        '杂志不是这样工作的。它有封面节奏、有跨页大图、有故意的留白，也有你愿意为某一页停留的理由。',
        'Magazines don’t work this way. They have a cover cadence, full spreads, deliberate white space, and reasons to linger on a page.',
      ),
      {
        k: 'img',
        src: openMagazine,
        ratio: 1.5,
        cap: { o: '一张跨页，一半留给图，一半留给空白。', t: 'One spread: half for the picture, half for nothing.' },
      },
      p(
        '五十年代的瑞士设计师把这件事说得很清楚。[[国际主义设计风格|swiss]]用网格、无衬线字体和不对称的版面，让读者先看见顺序，再看见内容。留白在那里是编排的一部分，和字一样被认真对待。',
        'Swiss designers of the 1950s put it plainly. The [[International Typographic Style|swiss]] used grids, sans-serif type and asymmetric layouts so that readers saw the order first and the content second. White space was part of the composition, taken as seriously as the type.',
      ),
      q('翻页的那半秒，也是阅读的一部分。', 'The half-second of turning a page is part of reading, too.'),
      h('从任务变回欲望', 'From task back to desire'),
      p(
        '当我们把信息流重新排成“可逛”的拼贴，阅读会从任务变回欲望。你翻开的是一本每天自动更新的杂志。',
        'When the feed is laid out as a collage you can wander through, reading turns from a task back into a desire. What you open is a magazine that reprints itself every day.',
      ),
      p(
        '具体的做法很朴素：第一篇给一整版；有图的让图说话；没有图的，把标题排得足够大，让文字自己成为画面。',
        'The method is plain. Give the first story a full page. Where there’s a picture, let it speak. Where there isn’t, set the headline large enough to become the picture.',
      ),
      h('谁来当编辑', 'Who gets to be the editor'),
      p(
        '当然，杂志需要编辑。在本地优先的世界里，编辑可以是你——加上一个坐在旁边的阅读伴侣。',
        'Of course, a magazine needs an editor. In a local-first world that can be you, plus a reading companion in the next chair.',
      ),
      p(
        '它不替你决定读什么。它只在你合上这一页的时候，轻轻说一句：这篇，值得停一下。',
        'It doesn’t decide what you read. It only says, as you close the page: that one was worth the stop.',
      ),
    ],
  },
  {
    id: 'a2',
    source: 's3',
    lang: 'en',
    title: {
      o: 'AI companions are quietly becoming the new browser tabs',
      t: 'AI 伴读，正在悄悄变成新的浏览器标签页',
    },
    summary: {
      o: 'Not chatbots. Not search. Something closer to a reading buddy.',
      t: '不是聊天机器人，也不是搜索。更像一个陪你看书的朋友。',
    },
    minutesAgo: 2 * HOUR,
    cover: { src: twoChairs, ratio: 0.74 },
    body: [
      p(
        'The best AI features in reading apps don’t try to finish the article for you.',
        '阅读应用里最好的 AI 功能，不会急着替你把文章读完。',
      ),
      p(
        'They sit nearby. They notice what you lingered on. They offer a short take, a sharper question, a quieter joke. They make solitude feel less empty without turning reading into a group chat.',
        '它们坐在旁边，留意你在哪里停下来，给一句短评、一个更尖的问题、一个更轻的玩笑。独处因此没那么空，阅读也没有变成群聊。',
      ),
      h('The tab you never close', '那个从不关掉的标签页'),
      p(
        'Count the tabs you keep open for weeks. A few are articles you mean to finish. A few are tools. And lately, one of them is a conversation.',
        '数一数那些开了好几周的标签页：几篇打算读完的文章，几个工具，而最近，其中一个变成了一段对话。',
      ),
      p(
        'It used to be a search box. You’d ask, copy, leave. Now people leave it open the way they leave a radio on in the kitchen.',
        '以前那里是一个搜索框：提问，复制，离开。现在人们让它一直开着，就像厨房里开着的收音机。',
      ),
      h('Nearby, not in the way', '在旁边，别挡路'),
      p(
        'Proximity is the whole trick. A companion that covers the page is an interruption. One that waits at the margin is company.',
        '关键全在距离。盖住页面的是打扰，等在页边的才叫陪伴。',
      ),
      q('Good company knows when to be quiet.', '好的陪伴，知道什么时候该安静。'),
      p(
        'The designers I spoke with kept returning to the same image: two people reading in the same room, different books, occasionally looking up.',
        '和我聊过的设计师总会提到同一个画面：两个人在同一间屋子里，读各自的书，偶尔抬头。',
      ),
      h('The bet', '这场赌注'),
      p('That’s the bet: companionship over automation.', '赌的就是这个：陪伴，胜过自动化。'),
      p(
        'Automation asks how fast you can be done. Companionship asks whether you’d like to stay a little longer. Only one of those makes you open the app again tomorrow.',
        '自动化问你多快能结束，陪伴问你要不要再待一会儿。只有后者，会让你明天再打开它。',
      ),
    ],
  },
  {
    id: 'a14',
    source: 's10',
    lang: 'zh',
    title: { o: '雨落在屋檐上：一期没有人说话的播客', t: 'Rain on the eaves: an episode where nobody speaks' },
    summary: {
      o: '十二分钟，一场雨从来到走。录音机放在二楼窗台，之后谁也没碰它。',
      t: 'Twelve minutes, one rain from arrival to leaving. The recorder sat on a second-floor windowsill and nobody touched it again.',
    },
    minutesAgo: 2 * HOUR + 40,
    cover: { src: rainEaves, ratio: 1.5 },
    audio: { seconds: 740 },
    body: [
      h('雨前', 'Before'),
      cue(0, '窗推开一条缝，风先进来。', 'The window opens a crack. The wind comes in first.'),
      cue(48, '远处有车经过，路面还是干的。', 'A car passes, far off. The road is still dry.'),
      cue(110, '第一滴落在铁皮棚上，隔了很久才有第二滴。', 'The first drop lands on the tin shed. The second takes its time.'),
      h('雨中', 'During'),
      cue(160, '密起来了，已经分不清一滴和一滴。', 'It thickens. You can no longer tell one drop from the next.'),
      cue(250, '屋檐开始往下挂水，声音变低，变宽。', 'Water begins to hang from the eaves. The sound turns lower, and wider.'),
      cue(336, '很远的一声雷。楼下有人把衣服收进去。', 'Thunder, a long way off. Someone downstairs takes in the laundry.'),
      cue(440, '最大的一阵。', 'The heaviest stretch.'),
      h('雨后', 'After'),
      cue(545, '慢下来，只剩屋檐在滴。', 'It slows. Only the eaves are dripping.'),
      cue(620, '虫子重新开始叫。', 'The insects start again.'),
      cue(690, '有人把窗关上了。', 'Someone closes the window.'),
    ],
  },
  {
    id: 'a3',
    source: 's4',
    lang: 'en',
    title: {
      o: 'Show HN: A local-first RSS reader that talks back',
      t: 'Show HN：一个会和你说话的本地优先 RSS 阅读器',
    },
    summary: {
      o: 'No account. No cloud timeline. Just you, your feeds, and a quiet companion.',
      t: '没有账号，没有云端时间线。只有你、你的订阅，和一个安静的同伴。',
    },
    minutesAgo: 3 * HOUR + 20,
    body: [
      p('Local-first is not nostalgia. It’s a boundary.', '本地优先不是怀旧，它是一条边界。'),
      p(
        'Your feeds, your notes, your late-night rabbit holes — they don’t need a server to feel real. A reader that talks back can still keep every word on your device.',
        '你的订阅、你的笔记、你深夜里掉进去的兔子洞，都不需要一台服务器才算真实。一个会回话的阅读器，依然可以把每个字留在你的设备上。',
      ),
      h('Why local', '为什么是本地'),
      p(
        'The idea isn’t new. Ink & Switch wrote it down in 2019 as [[seven ideals for local-first software|localfirst]]: fast, yours, and still there in ten years.',
        '这个想法并不新。Ink & Switch 在 2019 年把它写成了[[本地优先软件的七个理想|localfirst]]：快，属于你，十年后还在。',
      ),
      p(
        'A reading history is a diary you didn’t mean to write. Keep it where you keep your diary.',
        '阅读记录是一本你无意间写下的日记。日记放在哪儿，它就该放在哪儿。',
      ),
      h('Why talk back', '为什么要回话'),
      p(
        'Bring your own key, pick a model, give it a temper. Then read as usual. When you open the comments, someone is already there.',
        '带上你自己的 Key，挑一个模型，给它一点脾气，然后照常阅读。当你点开评论时，已经有人在那儿了。',
      ),
      h('What it won’t do', '它不会做什么'),
      p(
        'No streaks, no leaderboard, no weekly report. If you don’t open it for a month, nothing happens.',
        '没有打卡，没有排行榜，没有周报。一个月不打开它，什么也不会发生。',
      ),
    ],
  },
  {
    id: 'a4',
    source: 's5',
    lang: 'zh',
    title: {
      o: '圆角、毛玻璃与留白：2026 移动端高级感的三件套',
      t: 'Corners, frost and white space: the 2026 kit for quiet luxury on mobile',
    },
    summary: {
      o: '高级感不是堆特效。是克制的材质、可信的层级，和让人想多停一秒的呼吸感。',
      t: 'Refinement isn’t stacked effects. It’s restrained material, believable hierarchy, and enough air to make you stay one more second.',
    },
    minutesAgo: 5 * HOUR,
    cover: { src: frostedGlass, ratio: 1.5 },
    body: [
      p('高级感很少来自更多控件。它来自：', 'Refinement rarely comes from more controls. It comes from:'),
      {
        k: 'ol',
        items: [
          { o: '可信的层级，什么先被看见', t: 'Believable hierarchy: what gets seen first' },
          { o: '克制的材质，玻璃是空气，不是塑料', t: 'Restrained material: glass is air, not plastic' },
          { o: '让人愿意多停一秒的节奏，动效、触感、呼吸', t: 'A rhythm that earns one more second: motion, touch, breath' },
        ],
      },
      h('圆角', 'Corners'),
      p(
        '圆角的大小应该跟着物体的大小走。卡片 14，胶囊 28，按钮 12。数字不重要，重要的是它们像同一双手磨出来的。',
        'The radius should follow the size of the object. 14 for a card, 28 for a capsule, 12 for a button. The numbers matter less than the sense that one pair of hands sanded them all.',
      ),
      h('毛玻璃', 'Frost'),
      p(
        '毛玻璃只该出现在真正悬浮的东西上。整页都是玻璃，就等于没有玻璃。',
        'Frost belongs only on things that truly float. When the whole page is glass, nothing is.',
      ),
      p(
        '好的玻璃会让你注意到它后面有东西，然后忘掉它。',
        'Good glass makes you notice there is something behind it, and then lets you forget the glass.',
      ),
      h('留白', 'White space'),
      p(
        '移动端尤其如此。拇指会原谅功能缺失，但不会原谅廉价感。',
        'This is truest on mobile. A thumb forgives a missing feature. It doesn’t forgive cheapness.',
      ),
      p(
        '留白最难的部分是守住它。每一次评审，都会有人指着那块空地说：这里是不是可以放点什么。',
        'The hardest part of white space is defending it. In every review someone points at the empty area and asks whether something could go there.',
      ),
      p('答案通常是：可以，但不放。', 'The answer is usually: it could. It won’t.'),
    ],
  },
  {
    id: 'a5',
    source: 's6',
    lang: 'zh',
    title: {
      o: '内容平台的下一站：从“刷完”到“留下痕迹”',
      t: 'The next stop for content platforms: from finishing the feed to leaving a trace',
    },
    summary: {
      o: '收藏夹吃灰的反面，是一条有温度的时间轴。',
      t: 'The opposite of a dusty bookmarks folder is a timeline with some warmth in it.',
    },
    minutesAgo: 8 * HOUR,
    cover: { src: snowTrail, ratio: 1.5 },
    body: [
      p('收藏是一种轻微的承诺：这篇值得回头。', 'A bookmark is a small promise: this one is worth coming back to.'),
      p(
        '如果承诺之后只剩一个冰冷的文件夹，温度就断了。把收藏、短评、驻留、偶发的小记录串成时间轴，应用才会像在陪你生活，而不是在记账。',
        'If all that follows the promise is a cold folder, the warmth is gone. String bookmarks, short comments, pauses and small accidents into a timeline, and the app starts to feel like company rather than bookkeeping.',
      ),
      h('记账，还是手账', 'Ledger or journal'),
      p(
        '记账关心总数：读了多少篇，花了多少分钟，连续了几天。手账只记下那天发生过什么。',
        'A ledger cares about totals: how many articles, how many minutes, how many days in a row. A journal only writes down what happened that day.',
      ),
      p(
        '两者用的可能是同一份数据，语气却完全不同。一个在催你，一个在等你。',
        'Both may draw on the same data, yet the tone couldn’t be more different. One hurries you. The other waits for you.',
      ),
      h('痕迹的分寸', 'How much trace is enough'),
      p(
        '痕迹要少。三分钟以上的停留才算停留，夜读一天只记一次。再多，就成了监控。',
        'Keep traces few. A pause counts only after three minutes; a late night is noted once a day. Any more and it becomes surveillance.',
      ),
      p(
        '最好的那种，是你一个月后翻到它，会想起当时窗外的天气。',
        'The best kind is the one you come across a month later and remember the weather outside the window.',
      ),
    ],
  },
  {
    id: 'a13',
    source: 's9',
    lang: 'zh',
    title: { o: '给桌面留一块什么都不放的地方', t: 'Leave one corner of your desktop empty' },
    summary: {
      o: '试了一周只开一个窗口。效率没有变高，但人安静了。',
      t: 'A week with a single window open. I didn’t get more done, but I got quieter.',
    },
    minutesAgo: 9 * HOUR + 30,
    cover: { src: stepsShadow, ratio: 0.86 },
    body: [
      p('这一周没有推荐新软件。', 'No new app to recommend this week.'),
      p(
        '我把常驻托盘的十一个图标退到只剩两个，桌面上的文件全部收进一个叫“以后”的文件夹，然后每次只开一个窗口。',
        'I cut eleven tray icons down to two, swept every file on the desktop into a folder called “Later”, and opened one window at a time.',
      ),
      h('第一天', 'Day one'),
      p('手会自己去找 Alt + Tab，扑了个空。', 'My hand went looking for Alt + Tab by itself, and found nothing there.'),
      h('第三天', 'Day three'),
      p(
        '开始注意到壁纸。那是两年前在海边拍的，我几乎没看过它。',
        'I started noticing the wallpaper. I took it by the sea two years ago and had hardly looked at it since.',
      ),
      h('第七天', 'Day seven'),
      p('“以后”那个文件夹，我一次也没有打开。', 'I never once opened the folder called “Later”.'),
    ],
  },
  {
    id: 'a6',
    source: 's7',
    lang: 'zh',
    title: { o: '为什么大脑喜欢不规则的信息拼贴', t: 'Why the brain enjoys an irregular collage' },
    summary: {
      o: '整齐网格很安全，但探索欲往往来自轻微的不对称。',
      t: 'Tidy grids feel safe, but curiosity often starts with a slight asymmetry.',
    },
    minutesAgo: 11 * HOUR,
    body: [
      p('规则网格节省认知，不规则拼贴唤起探索。', 'Regular grids save effort. Irregular collage wakes up exploration.'),
      h('下一张不确定', 'Not knowing what’s next'),
      p(
        'Instagram 探索页之所以耐刷，不只是内容，而是“下一张不确定”的轻微惊喜。RSS 也可以借用这套节奏：有图走图，无图把文字排成有份量的卡片。',
        'What keeps Instagram’s Explore page scrollable is more than its content. It’s the mild surprise of not knowing what’s next. RSS can borrow the rhythm: pictures where there are pictures, weighty type cards where there aren’t.',
      ),
      h('乱，但有底线', 'Loose, with a floor'),
      p(
        '拼贴要有一条看不见的线：列宽一致，间距一致，只让高度自由。眼睛抓得住秩序，才有余力去好奇。',
        'A collage needs one invisible line: equal columns, equal gaps, free heights. Only when the eye can hold on to order does it have the energy to be curious.',
      ),
    ],
  },
  {
    id: 'a7',
    source: 's2',
    lang: 'zh',
    title: { o: '在安卓上做一支“有玻璃质感”的底栏', t: 'Building a bottom bar that feels like glass on Android' },
    summary: {
      o: '不是照抄 iOS，而是借材质语言，让导航变得轻一点。',
      t: 'Borrowing the language of a material to make navigation a little lighter.',
    },
    minutesAgo: 14 * HOUR,
    cover: { src: thinIce, ratio: 1 },
    body: [
      p('悬浮底栏要轻。', 'A floating bar should be light.'),
      p(
        '轻的意思是：不抢内容、不贴死屏幕、在滚动时仍可辨认。毛玻璃是手段，目的是让导航像浮在空气里的一层薄冰。',
        'Light means it doesn’t compete with the content, doesn’t cling to the edge, and stays legible while you scroll. Frost is the means. The goal is navigation that hovers like a thin sheet of ice.',
      ),
      h('三层就够', 'Three layers are enough'),
      p(
        '一层模糊，一层从左上到右下的渐变填充，一圈几乎看不见的高光描边。再多一层，就开始像塑料。',
        'One layer of blur, one gradient fill from top left to bottom right, one highlight edge you can barely see. Add a fourth and it begins to look like plastic.',
      ),
      h('别让列表也变成玻璃', 'Keep the list out of it'),
      p(
        '模糊很贵。只把它留给底栏和抽屉，列表里的卡片老老实实用纸。',
        'Blur is expensive. Save it for the bar and the drawer, and let the cards in the list be paper.',
      ),
    ],
  },
  {
    id: 'a8',
    source: 's8',
    lang: 'zh',
    title: { o: '有没有人在用 LLM 当阅读批注？', t: 'Anyone using an LLM for reading annotations?' },
    summary: {
      o: '不是让它替你读，是让它坐在旁边，偶尔插一句。',
      t: 'Let it sit beside you and chime in now and then.',
    },
    minutesAgo: 18 * HOUR,
    body: [
      p('批注的最高境界不是标准答案，而是一句刚好的旁白。', 'The best annotation is a well-timed aside.'),
      p(
        'LLM 适合做这件事：短、准、带立场。它不替你读完，它让你更想读下去。',
        'LLMs suit the job: short, precise, with a point of view. They don’t finish the reading for you. They make you want to keep going.',
      ),
      h('我现在的用法', 'How I use it now'),
      p(
        '四个角色，各有各的脾气。读完一篇，他们各说一句，我挑一个回嘴。',
        'Four characters, each with a temper. When I finish a piece they say one line each, and I pick one to argue with.',
      ),
      h('一点副作用', 'One side effect'),
      p('开始为了回嘴，而读得更仔细。', 'I’ve started reading more carefully, just so I can talk back.'),
    ],
  },
  {
    id: 'a9',
    source: 's1',
    lang: 'zh',
    title: { o: 'OPML 仍是最浪漫的数据自由', t: 'OPML is still the most romantic kind of data freedom' },
    summary: {
      o: '一份列表，带走你所有的源。换应用时，世界还在。',
      t: 'One list carries all your feeds. Change apps, and the world is still there.',
    },
    minutesAgo: DAY + 2 * HOUR,
    cover: { src: cardCatalog, ratio: 0.92 },
    body: [
      p('OPML 看起来土，土得很自由。', 'OPML looks plain, and the plainness is what makes it free.'),
      p(
        '一份列表带走所有源。换应用、换手机、换十年后的你，订阅关系还在。本地优先的产品，应该把这种自由当成默认礼貌。',
        'One list carries every feed. Change apps, change phones, change into who you’ll be in ten years: the subscriptions are still there. A local-first product should treat that freedom as basic manners.',
      ),
      h('一个文本文件', 'A text file'),
      p(
        '它的全部就是一份 XML：每一行 outline 写着名字和地址。[[OPML 2.0 的规范|opml]]短到可以一口气读完。',
        'The whole thing is a piece of XML: each outline line holds a name and an address. [[The OPML 2.0 spec|opml]] is short enough to read in one sitting.',
      ),
      h('搬家', 'Moving house'),
      p(
        '我的第一份订阅列表导出于 2013 年 6 月的最后一天，Google Reader 关门的前一天。它后来搬过五次家，里面有些网站已经不在了，名字还留着。',
        'I exported my first list on the last day of June 2013, the day before Google Reader closed. It has moved house five times since. Some of the sites in it are gone. Their names are still there.',
      ),
      p(
        '每次导入新应用，看着那些圆标一个个亮起来，都像搬进新家后第一次开灯。',
        'Every time I import it somewhere new and watch the round icons light up one by one, it feels like switching on the lights in a new home for the first time.',
      ),
    ],
  },
  {
    id: 'a10',
    source: 's3',
    lang: 'en',
    title: {
      o: 'Notifications that feel like a friend texting a headline',
      t: '像朋友发来一条标题那样的通知',
    },
    summary: {
      o: '“3 new items” is dead. Context is the new badge.',
      t: '“3 条更新”已死。语境才是新的角标。',
    },
    minutesAgo: DAY + 6 * HOUR,
    cover: { src: birdsWire, ratio: 1.42 },
    body: [
      p('A good notification sounds like a friend who knows your taste.', '好的通知，听起来像一个懂你口味的朋友。'),
      p(
        'Not “3 new items”. More like: SSPAI has something for you, a piece about turning the feed into a magazine. Context is care.',
        '不是“3 条更新”，而是：少数派更新了，一篇讲把信息流做成杂志的。语境就是在意。',
      ),
      h('Say one thing', '只说一件事'),
      p(
        'Pick the one story this person would actually open, and say its name. Leave the rest for when they arrive.',
        '挑出这个人真的会点开的那一篇，说出它的名字。其余的，等他来了再说。',
      ),
      h('Then wait', '然后等'),
      p(
        'A friend doesn’t text twice when you don’t reply. Neither should an app.',
        '朋友不会因为你没回，就再发一条。应用也不该。',
      ),
    ],
  },
  {
    id: 'a11',
    source: 's5',
    lang: 'zh',
    title: { o: '夜间模式不该只是反色', t: 'Dark mode shouldn’t be an inversion' },
    summary: {
      o: '真正的暗色主题，是重新调过的纸张、油墨和强调色。',
      t: 'A real dark theme is paper, ink and accent, mixed again from scratch.',
    },
    minutesAgo: DAY + 10 * HOUR,
    body: [
      p('反色很省事，也很容易脏。', 'Inverting is easy, and easily muddy.'),
      p(
        '暗色主题要重新决定：纸张多深、文字多亮、强调色如何在夜里仍然干净。夜间模式是第二次设计，不是开关。',
        'A dark theme has to decide again: how deep the paper, how bright the text, how an accent stays clean at night. It is a second design, not a switch.',
      ),
      h('纸张', 'Paper'),
      p(
        '纯黑留给屏幕边缘，正文的纸用 #0A0A0A。卡片再亮一点点，层次就出来了。',
        'Keep pure black for the edge of the screen and set the page on #0A0A0A. Lift the cards just slightly and the layers appear.',
      ),
      h('油墨', 'Ink'),
      p(
        '正文不要用中灰。夜里看不清的字，会让人误以为自己累了。',
        'Don’t set body text in mid-grey. Words you can’t quite read at night make you think you’re the one who is tired.',
      ),
    ],
  },
  {
    id: 'a12',
    source: 's6',
    lang: 'zh',
    title: {
      o: '我们在一期产品里只做三件事：刷、聊、回看',
      t: 'Version one does three things: browse, talk, look back',
    },
    summary: {
      o: '功能可以以后加。气质必须第一天就在。',
      t: 'Features can come later. Character has to be there on day one.',
    },
    minutesAgo: 2 * DAY,
    cover: { src: threeBlocks, ratio: 1.12 },
    body: [
      p('刷：让你进来。', 'Browse: it brings you in.'),
      p('聊：让你留下观点。', 'Talk: it lets you leave an opinion.'),
      p('回看：让你感到被记住。', 'Look back: it makes you feel remembered.'),
      h('砍掉的清单', 'The list we cut'),
      p(
        '第一版砍掉了标签、文件夹、稍后读队列、阅读时长统计和分享海报。每一项都有人问起，也都没有人因此离开。',
        'The first version dropped tags, folders, a read-later queue, reading-time stats and share posters. Someone asked about each of them. Nobody left over it.',
      ),
      h('留下来的', 'What stayed'),
      p(
        '三件事做透，产品就有人格。其他的，可以以后慢慢长出来。',
        'Do three things all the way through and a product has a personality. The rest can grow in later.',
      ),
    ],
  },
];

export const articleById = new Map(articles.map((a) => [a.id, a]));

/** 首次打开时已经读过的几篇，让圆标墙有黑圈也有灰圈 */
export const initiallyRead = ['a6', 'a7', 'a12'];
export const initiallySaved = ['a2', 'a5', 'a9'];
