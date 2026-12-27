// 摘自 wepseed/assets/rsshub/radar_catalog.json
import type { RadarSource } from './types';

export const radarInstances = ["rsshub.app","rsshub.rssforever.com","hub.slarker.me","rsshub.pseudoyu.com","rsshub.rss.tips"];

export const radar: RadarSource[] = [
 {
  "id": "sspai",
  "name": "少数派",
  "site": "sspai.com",
  "blurb": "首页、专题、作者、Matrix",
  "routes": [
   {
    "name": "首页",
    "path": "/sspai/index",
    "params": []
   },
   {
    "name": "最新上架付费专栏",
    "path": "/sspai/series",
    "params": []
   },
   {
    "name": "Shortcuts Gallery",
    "path": "/sspai/shortcuts",
    "params": []
   },
   {
    "name": "Matrix",
    "path": "/sspai/matrix",
    "params": []
   },
   {
    "name": "作者",
    "path": "/sspai/author/:id",
    "params": [
     {
      "key": "id",
      "hint": "",
      "eg": "796518"
     }
    ]
   },
   {
    "name": "专栏",
    "path": "/sspai/column/:id",
    "params": [
     {
      "key": "id",
      "hint": "专栏 id",
      "eg": "262"
     }
    ]
   }
  ]
 },
 {
  "id": "bilibili",
  "name": "哔哩哔哩",
  "site": "bilibili.com",
  "blurb": "UP 投稿 / 动态 / 番剧 / 排行榜等",
  "routes": [
   {
    "name": "UP 主投稿",
    "path": "/bilibili/user/video/:uid",
    "params": [
     {
      "key": "uid",
      "hint": "用户 id, 可在 UP 主主页中找到",
      "eg": "2267573"
     }
    ]
   },
   {
    "name": "UP 主动态",
    "path": "/bilibili/user/dynamic/:uid",
    "params": [
     {
      "key": "uid",
      "hint": "用户 id, 可在 UP 主主页中找到",
      "eg": "2267573"
     }
    ]
   },
   {
    "name": "UP 主图文",
    "path": "/bilibili/user/article/:uid",
    "params": [
     {
      "key": "uid",
      "hint": "用户 id, 可在 UP 主主页中找到",
      "eg": "334958638"
     }
    ]
   },
   {
    "name": "UP 主默认收藏夹",
    "path": "/bilibili/user/fav/:uid",
    "params": [
     {
      "key": "uid",
      "hint": "用户 id, 可在 UP 主主页中找到",
      "eg": "2267573"
     }
    ]
   },
   {
    "name": "UP 主投币视频",
    "path": "/bilibili/user/coin/:uid",
    "params": [
     {
      "key": "uid",
      "hint": "用户 id, 可在 UP 主主页中找到",
      "eg": "208259"
     }
    ]
   },
   {
    "name": "用户追番列表",
    "path": "/bilibili/user/bangumi/:uid",
    "params": [
     {
      "key": "uid",
      "hint": "用户 id",
      "eg": "208259"
     }
    ]
   }
  ]
 },
 {
  "id": "xiaoyuzhou",
  "name": "小宇宙",
  "site": "xiaoyuzhoufm.com",
  "blurb": "播客",
  "routes": [
   {
    "name": "播客",
    "path": "/xiaoyuzhou/podcast/:id",
    "params": [
     {
      "key": "id",
      "hint": "播客 id 或单集 id，可以在小宇宙播客的 URL 中找到",
      "eg": "6021f949a789fca4eff4492c"
     }
    ]
   }
  ]
 },
 {
  "id": "zhihu",
  "name": "知乎",
  "site": "zhihu.com",
  "blurb": "用户、收藏夹、日报、热榜",
  "routes": [
   {
    "name": "用户动态",
    "path": "/zhihu/people/activities/:id",
    "params": [
     {
      "key": "id",
      "hint": "作者 id，可在用户主页 URL 中找到",
      "eg": "diygod"
     }
    ]
   },
   {
    "name": "用户回答",
    "path": "/zhihu/people/answers/:id",
    "params": [
     {
      "key": "id",
      "hint": "作者 id，可在用户主页 URL 中找到",
      "eg": "diygod"
     }
    ]
   },
   {
    "name": "用户想法",
    "path": "/zhihu/people/pins/:id",
    "params": [
     {
      "key": "id",
      "hint": "作者 id，可在用户主页 URL 中找到",
      "eg": "kan-dan-45"
     }
    ]
   },
   {
    "name": "收藏夹",
    "path": "/zhihu/collection/:id",
    "params": [
     {
      "key": "id",
      "hint": "收藏夹 id，可在收藏夹页面 URL 中找到",
      "eg": "26444956"
     }
    ]
   },
   {
    "name": "专栏",
    "path": "/zhihu/zhuanlan/:id",
    "params": [
     {
      "key": "id",
      "hint": "专栏 id，可在专栏主页 URL 中找到",
      "eg": "googledevelopers"
     }
    ]
   },
   {
    "name": "知乎日报",
    "path": "/zhihu/daily",
    "params": []
   }
  ]
 },
 {
  "id": "douban",
  "name": "豆瓣",
  "site": "douban.com",
  "blurb": "书影音、小组、豆列、用户日记",
  "routes": [
   {
    "name": "即将上映的电影",
    "path": "/douban/movie/later",
    "params": []
   },
   {
    "name": "一周口碑榜",
    "path": "/douban/movie/weekly",
    "params": []
   },
   {
    "name": "豆瓣电影分类",
    "path": "/douban/movie/classification",
    "params": []
   },
   {
    "name": "最新增加的音乐",
    "path": "/douban/music/latest",
    "params": []
   },
   {
    "name": "豆瓣小组",
    "path": "/douban/group/:groupid",
    "params": [
     {
      "key": "groupid",
      "hint": "豆瓣小组的 id",
      "eg": "648102"
     }
    ]
   },
   {
    "name": "用户广播",
    "path": "/douban/people/:userid/status",
    "params": [
     {
      "key": "userid",
      "hint": "整数型用户 id",
      "eg": "75118396"
     }
    ]
   }
  ]
 },
 {
  "id": "weibo",
  "name": "微博",
  "site": "weibo.com",
  "blurb": "用户时间线、关键词、超话",
  "routes": [
   {
    "name": "博主",
    "path": "/weibo/user/:uid",
    "params": [
     {
      "key": "uid",
      "hint": "用户 id, 博主主页打开控制台执行 $CONFIG.oid 获取",
      "eg": "1195230310"
     }
    ]
   },
   {
    "name": "关键词",
    "path": "/weibo/keyword/:keyword",
    "params": [
     {
      "key": "keyword",
      "hint": "你想订阅的微博关键词",
      "eg": "RSSHub"
     }
    ]
   },
   {
    "name": "超话",
    "path": "/weibo/super_index/:id",
    "params": [
     {
      "key": "id",
      "hint": "超话ID",
      "eg": "1008084989d223732bf6f02f75ea30efad58a9"
     }
    ]
   }
  ]
 },
 {
  "id": "jike",
  "name": "即刻",
  "site": "m.okjike.com",
  "blurb": "用户动态、圈子",
  "routes": [
   {
    "name": "用户动态",
    "path": "/jike/user/:id",
    "params": [
     {
      "key": "id",
      "hint": "",
      "eg": "3EE02BC9-C5B3-4209-8750-4ED1EE0F67BB"
     }
    ]
   },
   {
    "name": "圈子",
    "path": "/jike/topic/:id",
    "params": [
     {
      "key": "id",
      "hint": "",
      "eg": "556688fae4b00c57d9dd46ee"
     }
    ]
   },
   {
    "name": "圈子 - 纯文字",
    "path": "/jike/topic/text/:id",
    "params": [
     {
      "key": "id",
      "hint": "",
      "eg": "553870e8e4b0cafb0a1bef68"
     }
    ]
   }
  ]
 },
 {
  "id": "v2ex",
  "name": "V2EX",
  "site": "v2ex.com",
  "blurb": "节点、主题、用户",
  "routes": [
   {
    "name": "最热 / 最新主题",
    "path": "/v2ex/topics/:type",
    "params": [
     {
      "key": "type",
      "hint": "主题类型",
      "eg": "latest"
     }
    ]
   },
   {
    "name": "标签",
    "path": "/v2ex/tab/:tabid",
    "params": [
     {
      "key": "tabid",
      "hint": "tab标签ID,在 URL 可以找到",
      "eg": "hot"
     }
    ]
   }
  ]
 },
 {
  "id": "github",
  "name": "GitHub",
  "site": "github.com",
  "blurb": "Issue / PR / Trending / 用户仓库与动态",
  "routes": [
   {
    "name": "User Repo",
    "path": "/github/repos/:user",
    "params": [
     {
      "key": "user",
      "hint": "GitHub username",
      "eg": "DIYgod"
     }
    ]
   },
   {
    "name": "Repo Issues",
    "path": "/github/issue/:user/:repo",
    "params": [
     {
      "key": "user",
      "hint": "GitHub username",
      "eg": "DIYgod"
     },
     {
      "key": "repo",
      "hint": "GitHub repo name",
      "eg": "RSSHub"
     }
    ]
   },
   {
    "name": "Trending",
    "path": "/github/trending/:since/:language",
    "params": [
     {
      "key": "since",
      "hint": "time range",
      "eg": "daily"
     },
     {
      "key": "language",
      "hint": "",
      "eg": "javascript"
     }
    ]
   },
   {
    "name": "User Followers",
    "path": "/github/user/followers/:user",
    "params": [
     {
      "key": "user",
      "hint": "GitHub username",
      "eg": "HenryQW"
     }
    ]
   },
   {
    "name": "Repo Stars",
    "path": "/github/stars/:user/:repo",
    "params": [
     {
      "key": "user",
      "hint": "GitHub username",
      "eg": "DIYgod"
     },
     {
      "key": "repo",
      "hint": "GitHub repo name",
      "eg": "RSSHub"
     }
    ]
   },
   {
    "name": "Repo Branches",
    "path": "/github/branches/:user/:repo",
    "params": [
     {
      "key": "user",
      "hint": "User name",
      "eg": "DIYgod"
     },
     {
      "key": "repo",
      "hint": "Repo name",
      "eg": "RSSHub"
     }
    ]
   }
  ]
 },
 {
  "id": "youtube",
  "name": "YouTube",
  "site": "youtube.com",
  "blurb": "频道/播放列表",
  "routes": [
   {
    "name": "Channel with id",
    "path": "/youtube/channel/:id",
    "params": [
     {
      "key": "id",
      "hint": "YouTube channel id",
      "eg": "UCDwDMPOZfxVV0x_dz0eQ8KQ"
     }
    ]
   },
   {
    "name": "Playlist",
    "path": "/youtube/playlist/:id",
    "params": [
     {
      "key": "id",
      "hint": "YouTube playlist id",
      "eg": "PLqQ1RwlxOgeLTJ1f3fNMSwhjVgaWKo_9Z"
     }
    ]
   },
   {
    "name": "Subscriptions",
    "path": "/youtube/subscriptions",
    "params": []
   }
  ]
 },
 {
  "id": "telegram",
  "name": "Telegram",
  "site": "t.me",
  "blurb": "公开频道。私有频道通常需要实例配置",
  "routes": [
   {
    "name": "Channel",
    "path": "/telegram/channel/:username",
    "params": [
     {
      "key": "username",
      "hint": "channel username",
      "eg": "awesomeRSSHub"
     }
    ]
   },
   {
    "name": "Sticker Pack",
    "path": "/telegram/stickerpack/:name",
    "params": [
     {
      "key": "name",
      "hint": "",
      "eg": "DIYgod"
     }
    ]
   },
   {
    "name": "Telegram Blog",
    "path": "/telegram/blog",
    "params": []
   }
  ]
 },
 {
  "id": "hackernews",
  "name": "Hacker News",
  "site": "ycombinator.com",
  "blurb": "",
  "routes": [
   {
    "name": "Stories",
    "path": "/hackernews",
    "params": []
   }
  ]
 },
 {
  "id": "xiaohongshu",
  "name": "小红书",
  "site": "xiaohongshu.com",
  "blurb": "用户笔记 / 专辑",
  "routes": [
   {
    "name": "专辑",
    "path": "/xiaohongshu/board/:board_id",
    "params": [
     {
      "key": "board_id",
      "hint": "专辑 ID",
      "eg": "5db6f79200000000020032df"
     }
    ]
   }
  ]
 },
 {
  "id": "juejin",
  "name": "掘金",
  "site": "juejin.cn",
  "blurb": "文章、沸点、用户",
  "routes": [
   {
    "name": "用户文章",
    "path": "/juejin/posts/:id",
    "params": [
     {
      "key": "id",
      "hint": "用户 id, 可在用户页 URL 中找到",
      "eg": "3051900006845944"
     }
    ]
   },
   {
    "name": "分类",
    "path": "/juejin/category/:category",
    "params": [
     {
      "key": "category",
      "hint": "分类名",
      "eg": "frontend"
     }
    ]
   },
   {
    "name": "标签",
    "path": "/juejin/tag/:tag",
    "params": [
     {
      "key": "tag",
      "hint": "标签名，可在标签 URL 中找到",
      "eg": "JavaScript"
     }
    ]
   },
   {
    "name": "热门",
    "path": "/juejin/trending/:category/:type",
    "params": [
     {
      "key": "category",
      "hint": "分类名",
      "eg": "ios"
     },
     {
      "key": "type",
      "hint": "类型",
      "eg": "monthly"
     }
    ]
   },
   {
    "name": "沸点",
    "path": "/juejin/pins",
    "params": []
   },
   {
    "name": "小册",
    "path": "/juejin/books",
    "params": []
   }
  ]
 },
 {
  "id": "36kr",
  "name": "36 氪",
  "site": "36kr.com",
  "blurb": "快讯与资讯热榜",
  "routes": [
   {
    "name": "资讯热榜",
    "path": "/36kr/hot-list",
    "params": []
   }
  ]
 },
 {
  "id": "solidot",
  "name": "Solidot",
  "site": "solidot.org",
  "blurb": "",
  "routes": [
   {
    "name": "最新消息",
    "path": "/solidot",
    "params": []
   }
  ]
 },
 {
  "id": "geekpark",
  "name": "极客公园",
  "site": "geekpark.net",
  "blurb": "",
  "routes": [
   {
    "name": "栏目",
    "path": "/geekpark",
    "params": []
   }
  ]
 },
 {
  "id": "pingwest",
  "name": "品玩",
  "site": "pingwest.com",
  "blurb": "",
  "routes": [
   {
    "name": "实时要闻",
    "path": "/pingwest/status",
    "params": []
   },
   {
    "name": "话题动态",
    "path": "/pingwest/tag/:tag/:type",
    "params": [
     {
      "key": "tag",
      "hint": "话题名或话题id, 可从话题页url中得到",
      "eg": "ChinaJoy"
     },
     {
      "key": "type",
      "hint": "内容类型",
      "eg": "1"
     }
    ]
   },
   {
    "name": "用户",
    "path": "/pingwest/user/:uid",
    "params": [
     {
      "key": "uid",
      "hint": "用户id, 可从用户主页中得到",
      "eg": "7781550877"
     }
    ]
   }
  ]
 },
 {
  "id": "theverge",
  "name": "The Verge",
  "site": "theverge.com",
  "blurb": "",
  "routes": [
   {
    "name": "Category",
    "path": "/theverge",
    "params": []
   }
  ]
 },
 {
  "id": "bbc",
  "name": "BBC",
  "site": "bbc.com",
  "blurb": "频道",
  "routes": [
   {
    "name": "Learning English",
    "path": "/bbc/learningenglish",
    "params": []
   },
   {
    "name": "Sport",
    "path": "/bbc/sport/:sport",
    "params": [
     {
      "key": "sport",
      "hint": "",
      "eg": "formula1"
     }
    ]
   },
   {
    "name": "Topics",
    "path": "/bbc/topics/:topic",
    "params": [
     {
      "key": "topic",
      "hint": "",
      "eg": "c77jz3md4rwt"
     }
    ]
   },
   {
    "name": "News",
    "path": "/bbc",
    "params": []
   }
  ]
 },
 {
  "id": "nature",
  "name": "Nature",
  "site": "nature.com",
  "blurb": "期刊栏目",
  "routes": [
   {
    "name": "Cover Story",
    "path": "/nature/cover",
    "params": []
   },
   {
    "name": "Nature News",
    "path": "/nature/news",
    "params": []
   },
   {
    "name": "Latest Research",
    "path": "/nature/research",
    "params": []
   },
   {
    "name": "Journal List",
    "path": "/nature/siteindex",
    "params": []
   }
  ]
 },
 {
  "id": "caixin",
  "name": "财新",
  "site": "caixin.com",
  "blurb": "",
  "routes": [
   {
    "name": "财新一线",
    "path": "/caixin/k",
    "params": []
   },
   {
    "name": "用户博客",
    "path": "/caixin/blog",
    "params": []
   },
   {
    "name": "新闻分类",
    "path": "/caixin/:column/:category",
    "params": [
     {
      "key": "column",
      "hint": "栏目名",
      "eg": "finance"
     },
     {
      "key": "category",
      "hint": "栏目下的子分类名",
      "eg": "regulation"
     }
    ]
   },
   {
    "name": "财新数据通",
    "path": "/caixin/database",
    "params": []
   },
   {
    "name": "财新周刊",
    "path": "/caixin/weekly",
    "params": []
   },
   {
    "name": "首页新闻",
    "path": "/caixin/article",
    "params": []
   }
  ]
 },
 {
  "id": "zaobao",
  "name": "联合早报",
  "site": "zaobao.com",
  "blurb": "",
  "routes": [
   {
    "name": "互动新闻",
    "path": "/zaobao/interactive-graphics",
    "params": []
   },
   {
    "name": "其他栏目",
    "path": "/zaobao/other",
    "params": []
   },
   {
    "name": "即时新闻",
    "path": "/zaobao/realtime",
    "params": []
   },
   {
    "name": "新闻",
    "path": "/zaobao/znews",
    "params": []
   }
  ]
 },
 {
  "id": "steam",
  "name": "Steam",
  "site": "store.steampowered.com",
  "blurb": "愿望单、搜索、新闻",
  "routes": [
   {
    "name": "News",
    "path": "/steam/news/:appid",
    "params": [
     {
      "key": "appid",
      "hint": "",
      "eg": "958260"
     }
    ]
   },
   {
    "name": "Store Search",
    "path": "/steam/search/:params",
    "params": [
     {
      "key": "params",
      "hint": "",
      "eg": "sort_by=Released_DESC&tags=492&category1=10&os=linux"
     }
    ]
   }
  ]
 },
 {
  "id": "spotify",
  "name": "Spotify",
  "site": "open.spotify.com",
  "blurb": "艺人 / 播客 / 播放列表",
  "routes": [
   {
    "name": "Artist Albums",
    "path": "/spotify/artist/:id",
    "params": [
     {
      "key": "id",
      "hint": "Artist ID",
      "eg": "6k9TBCxyr4bXwZ8Y21Kwn1"
     }
    ]
   },
   {
    "name": "Playlist",
    "path": "/spotify/playlist/:id",
    "params": [
     {
      "key": "id",
      "hint": "Playlist ID",
      "eg": "4UBVy1LttvodwivPUuwJk2"
     }
    ]
   },
   {
    "name": "Show/Podcasts",
    "path": "/spotify/show/:id",
    "params": [
     {
      "key": "id",
      "hint": "Show ID",
      "eg": "5CfCWKI5pZ28U0uOzXkDHe"
     }
    ]
   }
  ]
 },
 {
  "id": "pixiv",
  "name": "pixiv",
  "site": "pixiv.net",
  "blurb": "用户投稿、排行榜",
  "routes": [
   {
    "name": "User Bookmark",
    "path": "/pixiv/user/bookmarks/:id",
    "params": [
     {
      "key": "id",
      "hint": "",
      "eg": "15288095"
     }
    ]
   },
   {
    "name": "Rankings",
    "path": "/pixiv/ranking/:mode",
    "params": [
     {
      "key": "mode",
      "hint": "rank type",
      "eg": "week"
     }
    ]
   },
   {
    "name": "Keyword",
    "path": "/pixiv/search/:keyword",
    "params": [
     {
      "key": "keyword",
      "hint": "keyword",
      "eg": "Nezuko"
     }
    ]
   },
   {
    "name": "User Activity",
    "path": "/pixiv/user/:id",
    "params": [
     {
      "key": "id",
      "hint": "",
      "eg": "15288095"
     }
    ]
   },
   {
    "name": "Novel Series",
    "path": "/pixiv/novel/series/:id",
    "params": [
     {
      "key": "id",
      "hint": "Series id, can be found in URL",
      "eg": "11586857"
     }
    ]
   },
   {
    "name": "User Novels",
    "path": "/pixiv/user/novels/:id",
    "params": [
     {
      "key": "id",
      "hint": "",
      "eg": "27104704"
     }
    ]
   }
  ]
 },
 {
  "id": "bsky",
  "name": "Bluesky",
  "site": "bsky.app",
  "blurb": "用户与关键词",
  "routes": [
   {
    "name": "Keywords",
    "path": "/bsky/keyword/:keyword",
    "params": [
     {
      "key": "keyword",
      "hint": "N",
      "eg": "hello"
     }
    ]
   },
   {
    "name": "Feeds",
    "path": "/bsky/profile/:handle/feed/:space",
    "params": [
     {
      "key": "handle",
      "hint": "User handle, can be found in URL",
      "eg": "jaz.bsky.social"
     },
     {
      "key": "space",
      "hint": "Space ID, can be found in URL",
      "eg": "cv:cat"
     }
    ]
   },
   {
    "name": "Post",
    "path": "/bsky/profile/:handle",
    "params": [
     {
      "key": "handle",
      "hint": "User handle, can be found in URL",
      "eg": "bsky.app"
     }
    ]
   }
  ]
 },
 {
  "id": "mastodon",
  "name": "Mastodon",
  "site": "mastodon.social",
  "blurb": "实例用户/时间线",
  "routes": [
   {
    "name": "Hashtag timeline",
    "path": "/mastodon/tag/:site/:hashtag",
    "params": [
     {
      "key": "site",
      "hint": "",
      "eg": "mastodon.social"
     },
     {
      "key": "hashtag",
      "hint": "",
      "eg": "gochisou"
     }
    ]
   },
   {
    "name": "User timeline",
    "path": "/mastodon/acct/:acct/statuses",
    "params": [
     {
      "key": "acct",
      "hint": "",
      "eg": "Mastodon@mastodon.social"
     }
    ]
   }
  ]
 },
 {
  "id": "twitch",
  "name": "Twitch",
  "site": "twitch.tv",
  "blurb": "直播与视频",
  "routes": [
   {
    "name": "Live",
    "path": "/twitch/live/:login",
    "params": [
     {
      "key": "login",
      "hint": "Twitch username",
      "eg": "riotgames"
     }
    ]
   },
   {
    "name": "Stream Schedule",
    "path": "/twitch/schedule/:login",
    "params": [
     {
      "key": "login",
      "hint": "Twitch username",
      "eg": "riotgames"
     }
    ]
   },
   {
    "name": "Channel Video",
    "path": "/twitch/video/:login",
    "params": [
     {
      "key": "login",
      "hint": "Twitch username",
      "eg": "riotgames"
     }
    ]
   }
  ]
 }
];
