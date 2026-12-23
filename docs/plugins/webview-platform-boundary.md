# 动态订阅浏览器

插件声明来源、动作与最终 DOM 条件。宿主执行固定动作，插件不能注入 JavaScript。每次请求新建页面，读取后立即回收。浏览器配置按插件 ID 持久化，多个参数订阅可以共用站点会话。清除站点数据和卸载只处理对应插件。

| 平台 | 实现 |
| --- | --- |
| Windows | flutter_inappwebview、独立 WebView2 userDataFolder、导航及资源拦截。最小化后仅按低频周期刷新。 |
| Android | AndroidX WebKit 的独立 Profile、WebViewClient 和 ServiceWorkerClient，要求系统 WebView 支持这些功能。退至后台时停止导航，WorkManager 不创建页面。 |

Android WebKit 拒绝删除当前进程加载过的配置。清除或卸载时先持久化新的空配置映射，旧配置不再用于加载；仍被占用的配置会在下次冷启动时重试删除。因此退出登录立即生效，磁盘回收可能延后。Windows 在释放 WebView2 后删除对应目录，文件仍被占用时最多等两秒，仍失败会提示用户。

HTTP 传输固定连接 IP。WebView 使用浏览器网络栈，校验声明来源、可见请求和最终文档，无法保证每次浏览器内部重定向与连接都能被宿主观察。插件作者需列明页面脚本、API 和人工登录依赖的来源。

用户发起单次任务时可手动完成验证，批量任务只标记待处理。浏览器窗口不导出 Cookie。账号登录、真实人机验证及跨设备会话验收状态见 [验证记录](IMPLEMENTATION-STATUS.md)。
