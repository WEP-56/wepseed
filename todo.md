# Wepseed · 续读
- [x] Windows 音视频「一起聊」复用评论叠页，避免底栏遮挡输入框
- [x] Windows ME 读签静止清晰、宽屏轻翻，拾遗匣标签支持滚轮和拖动
- [x] 梳理 Flutter 双端入口、Drift、订阅、媒体与模型调用
- [x] 修复原版黑白轨道图标，替换 Android 普通与自适应资源、Windows 多尺寸 ICO
- [x] 扩展订阅格式与容错，补回归样本
- [x] Windows 独立刷新调度、平台设置和媒体播放
- [x] WebDAV 双向合并、凭据保护、设置入口与冲突测试
- [x] 核对 Chat Completions、Responses、Messages 及截断、拒答与参数兼容（保留原单次响应）
- [x] 静态检查、测试、构建，记录实机验收边界

## 复测入口

- 图标母版在 `tool_icon.dart`。运行 `flutter test tool_icon.dart` 导出透明前景、圆角底图和 Windows ICO，再运行 `dart run flutter_launcher_icons` 更新 Android 密度资源。
- 在 Set → RSS 添加网站首页，检查自动发现、RSS 1.0、Atom 相对链接和 JSON Feed 音频附件。网页需要声明 alternate 链接。
- Windows 启动及运行中按设置刷新，退出后停止。全屏视频用空格播放或暂停，左右键跳转 10 秒，Esc 返回。点击迷你播放器回到阅读页。
- 在 Set → RSS → WebDAV 同步中填写已存在的私有 HTTPS 目录，使用支持 Basic 认证和强 ETag 的服务器。先在 A 同步，再在 B 同步，最后回 A 同步一次。两端共享 `wepseed-v1.json`，手动触发。
- 订阅取并集，删除订阅不会传播，下次合并可能恢复。已读取并集，收藏支持取消。云端文件包含完整订阅地址和收藏正文，未额外加密。不要使用公开目录。模型密钥、评论、聊天与设备偏好留在本机。
- 网关回归覆盖三类协议的截断处理、旧 Chat 网关的参数降级。没有启用 SSE。真实模型、真实 WebDAV、设备播放和系统启动器显示尚需实机验收。

2026-12-22 验证通过。flutter analyze 无问题，flutter test --no-pub -j 1 共 88 项通过，Windows Release 和 Android Debug APK 构建成功。
ME 复测通过。新增 Windows 和 Android 翻面及 Windows 标签输入测试，全套 91 项通过，Windows Release 构建成功。实际显示器上的清晰度和动效观感待确认。

## v0.1.0 发布
- [x] 全局版本 0.1.0+14，双端构建、签名检查、打包与发布工作流
- [ ] 推送 main，再推注释标签 v0.1.0，核验 Actions 和公开附件
