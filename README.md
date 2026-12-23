![WEPSEED 在 Windows 桌面与 Android 手机上的阅读界面](image/wepseed.png)
![GIF 界面示意图](image/wepseed-readme.gif)

# WEPSEED

**把 RSS 读成一条有温度的信息流。**

等一班车的几分钟，在手机上读一则短文。回到桌前，把没看完的长文摊开，顺手听一期播客。WEPSEED 是一款为这些闲暇时刻做的 RSS 阅读器，支持 **Windows 和 Android**，无需注册账号。

[下载安装包](https://github.com/WEP-56/wepseed/releases/latest) · [反馈与分享订阅源](https://github.com/WEP-56/wepseed/issues) · [隐私说明](docs/PRIVACY.md)

## 两种读法

**Windows · 把文章摊在桌上**

打开订阅源、文章、评论，纸页依次叠在桌面上。宽窗里可以对照着读，窄窗里点一下书脊就能回到前一页。音频和视频也有自己的「一起聊」，可以边看边问。应用启动时会拉取更新，运行期间按设置的间隔刷新。

**Android · 把阅读装进口袋**

下拉刷新，轻点卡片进入正文。听播客时可以熄屏，用系统媒体通知控制播放。看视频时可以切到画中画。后台刷新和更新通知可在 Set 调整，实际执行时间受系统省电策略影响。

## 从一份订阅开始

1. 在 **Set → 信息源 → 添加订阅**（开发版；0.1.0 为 Set → RSS） 粘贴 RSS、Atom、JSON Feed 地址，或试试声明了订阅链接的网站首页。已有订阅可以通过 OPML 批量迁入。
2. 在 **New** 读正文、跳转目录、收藏文章，或者打开一期播客。Windows 全屏视频支持空格暂停、左右键跳转 10 秒、Esc 返回。
3. 偶尔翻到 **ME**，看看最近读过的文章。点一下节气卡片，翻到今天的读签。拾遗匣里还会慢慢攒下一些阅读纪念。

想试试音视频？可以订阅中文播客 [捕蛇者说](https://pythonhunter.org/episodes/feed.xml) 或视频节目 [MacBreak Weekly](https://feeds.twit.tv/mbw_video_hd.xml)。

## 让信息流更贴合自己（开发版）

场景只是不同的阅读空间，同一份订阅可以同时属于学习、新闻和日常。切换时只加载当前场景的内容，其他场景降频刷新。旧订阅库升级后仍是原来的「全部」。

没有标准 RSS 的公开内容也可通过声明式 JSON 插件订阅：在「信息源」粘贴清单、导入文件或绑定 HTTPS 直链，查看访问范围后再添加。可以试试 [Lofi Radio、SomaFM、V2EX 节点和 Anthropic 新闻的插件示例](docs/plugins/examples/README.md)。插件协议与施工边界见 [JSON 插件协议](wepseed-json-plugin.md)。

插件支持 HTTP、JSON API 与动态 WebView。动态页面按声明等待元素出现，登录及验证由用户手动完成。文章里的图片可直接阅读，音视频直链可以边加载边播放。

动态网页示例见 [Quotes to Scrape](docs/plugins/examples/quotes-webview.json)。Android 需要支持独立 Profile 的系统 WebView。

## 换一台设备，接着读

默认情况下，订阅、文章和阅读记录保存在本机。需要跨端互通时，在两台设备的 **Set → 信息源 → WebDAV 同步**（开发版） 填入同一个私有 HTTPS 目录，先在已有数据的设备上点「立即同步」，再到另一台设备上同步。

- 手动合并订阅、已读记录和收藏。取消收藏会同步，删除订阅不会传播，合并时可能重新出现。
- 服务器需支持 Basic 认证和强 ETag。同步文件 `wepseed-v1.json` 含订阅地址和收藏正文（开发版快照 v2 还包括场景、插件清单和普通文本参数），文件本身未额外加密，请使用可信的私有目录。
- 模型密钥、评论和聊天记录留在本机。使用可选 AI 功能时，相关内容会发送到你选择的模型服务商。音视频「一起聊」依据标题和节目说明回答。

## 选择安装包

前往 [GitHub Releases](https://github.com/WEP-56/wepseed/releases/latest) 下载对应文件。

| 设备 | 文件名后缀 |
| --- | --- |
| Windows 10 / 11 x64 | `windows-x64-setup.exe` |
| Android 大多数手机和平板 | `arm64-v8a.apk` |
| Android 旧款 32 位 ARM 设备 | `armeabi-v7a.apk` |
| Android x86_64 模拟器或设备 | `x86_64.apk` |

## 本地运行

```bash
flutter pub get
flutter run -d windows
# 或连接 Android 设备后运行
flutter run -d <device-id>
```

[发布工作流](.github/workflows/release.yml) 使用 Flutter 3.47.7。更新 `pubspec.yaml` 的版本和递增构建号后，推送同版本的 `vX.Y.Z` 标签，Actions 会构建 Windows Setup 和三个签名 APK，并将安装包及 SHA-256 清单一起发布。

[功能实现文档](docs/IMPLEMENTATION.md) · [MIT License](LICENSE)

## LinuxDo
此项目在 [Linux.do社区](https://linux.do/) 交流与推广
