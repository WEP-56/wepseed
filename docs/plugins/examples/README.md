# Wepseed 示例订阅

这些示例按 [Wepseed JSON 订阅插件协议 v1](../../../wepseed-json-plugin.md) 编写，均由第三方提供。通过 **Set → 信息源 → 添加订阅 → 选择文件** 安装单个 JSON，阅读访问来源与参数后确认添加。

从 v0.2.0 起，也可以在 **Set → 信息源 → 导入 → 插件仓库** 粘贴下方地址，点「订阅目录」后按需安装。目录收录表中前六个示例，两个实验插件需单独导入。

```text
https://raw.githubusercontent.com/WEP-56/wepseed/main/docs/plugins/examples/index.json
```

| 文件 | 用途 | 验证边界 |
| --- | --- | --- |
| [quotes-webview.json](quotes-webview.json) | 动态语录示例 | Windows 和 Android 模拟器实际加载、刷新和去重 |
| [lofi-radio.json](lofi-radio.json) | Lofi Radio | 播放时读取公开 MP3，支持按需流式获取 |
| somafm-recent.json | 可选 Groove Salad、Drone Zone 等电台的最近曲目 | 2026-12-23 匿名 GET Groove Salad 实际响应 200；日期字段是播放记录时间，不是抓取时间。只订阅曲目信息，不等同于播放音频。 |
| somafm-stations.json | 独立电台目录 | 2026-12-23 官方 channels.json 响应 200；播放列表是官方 .pls 链接，用户显式打开，不承诺宿主原生流播放。 |
| v2ex-node.json | V2EX 关注节点 | 2026-12-23 匿名 GET programmer 节点 200。使用站点公开 JSON，而非标准 RSS。 |
| anthropic-news.json | HTML 列表 + 打开时正文 | 2026-12-23 官网新闻列表与单篇文章 GET 均 200；依赖 HTML 结构，发布日期不含时区时按协议使用首次发现时间。 |
| [bilibili-up-videos-experimental.json](bilibili-up-videos-experimental.json) | 按 UID 读取 UP 主投稿，默认 80434084 | 实验。旧公开投稿接口本机匿名访问返回 -799；冷却后一次正常公开 WBI 投稿请求仍返回 HTTP/API -412，未取得真实列表；提供离线归档解析样本，不纳入默认索引。 |
| [bilibili-up-experimental.json](bilibili-up-experimental.json) | UP 主动态参数示范，默认 80434084 | 实验。动态接口本机匿名访问返回 -352 风控，未取得真实动态列表；不纳入默认索引。 |

## Bilibili

实验示例通过 JSON 的 response 声明业务错误码。视频使用公开原文链接。站点可能限制匿名访问。
