# Wepseed JSON 订阅插件协议 v1

**正式版 · 2026-12-23 · schemaVersion = 1**

本文定义插件文件及兼容宿主必须遵守的行为。实现进度见 [施工清单](todo-plugin.md)。示例使用保留域名，供本地样本测试。文中的“必须”“禁止”是兼容性要求，“建议”允许宿主根据设备条件调整。

一个 UTF-8 JSON 对象定义一个插件。插件声明从哪里读取列表、怎样取出每条文章、打开文章时怎样补齐正文。用户填写一组参数就得到一个订阅源。同一插件可以创建多个源，每个源可以加入多个场景。场景、刷新时间、阅读状态和用户凭据均由宿主管理。

## 1. 最小示例

假设页面中有 `<article><a href="/p/42">春季书单</a></article>`，下列插件生成标题为“春季书单”的文章，链接与默认 GUID 均为 `https://example.org/p/42`。没有正文规则时，阅读器提供原文入口。

```json
{
  "schemaVersion": 1,
  "id": "org.example.books",
  "version": "1.0.0",
  "name": "书单",
  "origins": ["https://example.org"],
  "list": {
    "request": {"url": "https://example.org/books"},
    "format": "html",
    "items": "article",
    "fields": {
      "title": {"selector": "a"},
      "link": {"selector": "a", "attr": "href"}
    }
  }
}
```

## 2. 文件与身份

| 顶层键 | 类型 | 约束 |
| --- | --- | --- |
| schemaVersion | 整数 | 必填，固定为 1 |
| id | 字符串 | 必填，匹配 `^[a-z][a-z0-9_-]*(\.[a-z][a-z0-9_-]*)+$`，最多 128 字符，建议反向域名，发布后保持不变 |
| version | 字符串 | 必填，三个非负十进制整数以点分隔，无前导零，按整数逐段比较，无预发布或构建后缀 |
| name | 字符串 | 必填，非空展示名 |
| author、description | 字符串 | 可选，纯文本 |
| homepage、icon | 字符串 | 可选，已声明来源下的绝对 HTTPS 地址 |
| origins | 字符串数组 | 必填，非空，精确的 HTTPS 源，如 `https://api.example.org`，可含端口，无路径、通配符或用户信息 |
| parameters | 对象数组 | 可选，默认空，见 §3 |
| list | 端点 | 必填，见 §4 |
| detail | 端点 | 可选，见 §6 |
| refresh | 对象 | 可选，仅含正整数 `minIntervalMinutes`，默认 15，只能延长自动刷新间隔 |

文件解压后最多 1 MiB。拒绝重复键、未知键、显式 null、类型错误、不支持的版本、无效表达式和未声明变量。错误要定位到字段路径。插件只提供声明，禁止可执行脚本、外部依赖和自定义原生调用。网页自身脚本只在 WebView 内运行。

订阅身份为插件 id 和全部生效参数的组合。参数先填默认值、去除首尾空白，再按键的 ASCII 顺序排列。宿主以该键值序列生成稳定身份。插件版本、标题、场景和安装地址均不参与。用户重复添加相同组合时复用源，可追加场景。修改身份参数创建新订阅，原订阅由用户决定是否保留。已有插件升级不得改变参数键集、类型或已有值的合法性，破坏兼容性须发布新 id。已保存的参数不随默认值变化。

## 3. 参数与模板

每个参数必填 `key`、`label`、`type`。键唯一，匹配 `^[A-Za-z][A-Za-z0-9_]*$`。类型为 `text` 或 `select`。仅 select 必须提供 `options`，为非空且不重复的非空字符串数组。可选 `default` 是合法的非空字符串。所有参数在提交时均须有值。参数是可同步的普通文本，禁止用于密码、Cookie 或令牌。

下表的请求模板变量只在 request.url 中生效；字段值 URL 模板是 §5 的独立能力，不共享本节变量。URL 的协议、主机和端口必须是字面量。路径段或查询值里的变量按 UTF-8 百分号编码一次，仅保留字母、数字和 `-._~`。拒绝形成点路径段的替换，禁止递归展开；模板中的字面百分号必须构成完整的百分号编码三元组，不能与变量替换拼成编码。

| 变量 | 范围 | 含义 |
| --- | --- | --- |
| `{{params.key}}` | 两端点 | key 对应的生效值 |
| `{{page}}`、`{{page0}}` | list | 同一页的 1 基和 0 基序号，首次刷新分别为 1、0 |
| `{{guid}}` | detail | 当前文章的稳定标识 |
| `{{link}}` | detail | 必须独占整个 URL，直接使用已解析的文章链接，重新校验来源 |

首次订阅、手动刷新和自动刷新均只读取第一页。仅当列表 URL 含页码模板时，单个订阅源页面提供“加载更多历史文章”。每次操作请求下一页，按 §5 去重入库，不触发新文章通知。成功入库后才推进该源的历史页码，普通刷新不重置进度。空数组或整页无新增 GUID 时停止本次翻页，失败保留原页码供重试。

## 4. 端点与请求

两个端点都必须提供 `request`、`format`、`fields`。list 还必须提供 `items`，detail 禁止提供。JSON list 可选 `itemsMode`（`array` 默认或 `entries`）及 `itemsRequire`，HTML list 与 detail 禁止提供。每个端点独立选择获取和解析方式，可组合 API 列表与网页正文。

| request 键 | 语义 |
| --- | --- |
| url | 必填，绝对 HTTPS 地址模板或整个 `{{link}}` |
| engine | 可选，默认 `http`，另支持 `webview` |
| method | 可选，v1 固定 `GET`，无请求体 |
| headers | HTTP 可选，仅允许 Accept、Accept-Language 的字符串字面量，键不区分大小写，禁止换行 |
| waitFor | WebView 必填，见 §7，HTTP 禁止 |
| actions | 仅 WebView 可选，按顺序执行的有限动作数组，见 §7 |
| requiresLogin | 仅 WebView 可选，布尔值，默认 false。为 true 时必须具备隔离的人工登录能力 |

HTTP 支持 `format` 为 `html` 或 `json`。WebView 取渲染后的 HTML，仅支持 `html`。HTTP 使用最终响应地址，WebView 使用最终文档地址作为相对链接的基准。HTTP JSON 按 UTF-8 解码，HTML 优先响应声明的字符集，其次文档声明，缺省 UTF-8。未知编码应报错。

HTTP 传输须校验展开后的地址、每次重定向和最终地址。只允许 origins 中的目标，按小写主机、标准化默认端口比较。禁止访问本机、内网、链路本地、保留地址和非网络协议，连接时复核解析结果。自动请求不得附带其他应用会话或插件安装地址的凭据。资源加载和正文展示限制见 §7。

JSON 端点可在与 fields 同级的 response 对象中声明业务错误，例如 `{"field":"code","rateLimited":[1001],"needsAction":[1002]}`。field 是响应根对象的字段名。两个可选数组列出互不重叠的整数码，分别触发与 429 相同的主机退避和手动处理提示。其余响应按正常字段规则解析。

## 5. 解析规则

**HTML** 的 items 是 CSS 选择器，按文档顺序取匹配元素。每个字段相对当前元素查询，详情相对整个文档查询。规则为对象，必填 `selector`，取第一个匹配，特殊值 `:scope` 表示当前根。可选 `attr` 默认 `text`，取后代纯文本，`html` 取内部 HTML，其他值取同名属性。可选 `remove` 为选择器数组，在匹配节点的副本中依次删除匹配的后代，再取值，不影响其他字段。选择器采用 Dart html 查询库支持的 CSS 子集，禁止依赖浏览器交互态或脚本。无匹配列表视为规则失配，避免静默停更。

**JSON** 默认的 items 必须指向数组（`itemsMode: "array"`）。对象字典列表可用 `itemsMode: "entries"`，此时 items 必须指向对象，按对象成员顺序生成每条合成行 `{"key": "属性名", "value": 原属性值}`，字段用 `$.key` 和 `$.value`（或 `$.value.title` 等）访问。原对象键可用作稳定 GUID，这不是执行脚本，也不改变原响应本体。空数组或空对象（对应模式下）是有效空列表，items 路径缺失或类型错误须报错。

JSON list 可用单个 `itemsRequire` 相对路径声明成员存在性门槛，例如 `"itemsRequire":"$.value.download"`。在逐字段提取之前检查该行：缺失、null、去除首尾空白后为空的字符串跳过；非空字符串、数字和布尔值（含 0 和 false）满足条件；目标为对象、数组或中间路径类型不符则报错。仅支持现有受限 JSON 路径，不提供条件比较、正则、用户脚本或任意表达式。门槛排除的行计入跳过诊断，但不计入无效候选行；若全部被门槛排除，本轮为有效空列表，非空的候选行全部解析无效仍按规则失配报错。

字段规则为 `{"path":"$.author.name"}`。仅支持根 `$`、点加标识符、非负十进制数组下标和双引号键，如 `$.data[0]["post-id"]`。禁止通配符、过滤器和脚本。items 的根为整个响应，列表字段的根为当前数组元素或上述合成行，详情字段的根为整个响应。字段只接收字符串、数字和布尔值，数字与布尔值转为 JSON 文本。

**字面值**：规则也可用 `{"value":"audio"}` 直接提供非空字符串，适用于 HTML 或 JSON。它与 `selector`、`path` 互斥，不能附加 HTML 提取专用的 `attr`、`remove`。字面值仍经过通用的空白、正则和字段类型校验；例如 `mediaType` 可声明为 `{"value":"audio"}`，不要求源站自己提供媒体类型字段。

**通用处理** 按以下顺序执行。任一字段可用非空规则数组表示回退，依次取首个处理后有效的值。数组不可嵌套。

1. 按端点格式提取，去除首尾空白。缺失、null、空串视为无值。
2. 可选 `pattern` 为 Dart RegExp 模式字符串，仅取首次匹配。可选整数 `group` 默认 0，须与 pattern 同用。未匹配视为无值。宿主须限制输入、执行时间并可中止解析。
3. 转换日期或解析 URL，校验字段。日期规则可带 `unit`，仅允许 `s` 或 `ms`，表示 Unix 整数秒或毫秒。未设时要求含时区的 ISO 8601 时间。统一存 UTC。URL 字段（`link`、`imageUrl`、`enclosureUrl`）可选 `urlTemplate`，如 `{"path":"$.key","urlTemplate":"https://example.org/songs/{{value}}"}`。模板必须是字面量绝对 HTTPS URL，来源已声明，且仅有一个 `{{value}}`，只能位于路径段或查询值中。将经过前两步的标量按 UTF-8 百分号编码一次，仅保留 RFC 3986 的非保留字符，拒绝形成点路径段的替换，再复核结果 URL；不允许替换主机、端口或协议，不展开参数或递归解释模板；字面百分号也必须有完整的两位十六进制编码。其余字段禁止 `urlTemplate`。

| list.fields 键 | 含义 |
| --- | --- |
| title | 必填，非空纯文本 |
| guid、link | 至少声明一个。guid 优先，缺失时使用去掉片段、保留查询串的绝对 link。禁止用标题、列表位置或抓取时间代替 |
| author、summary | 可选，纯文本 |
| publishedAt | 可选，缺失时使用首次发现时间，后续缺失不得重置 |
| contentHtml、contentText | 可选，正文，优先清洗后的 HTML，纯文本可作回退 |
| imageUrl | 可选，封面 |
| mediaType | 可选，取值 blog、audio、video，默认 blog |
| enclosureUrl、enclosureMime | 可选，媒体地址和 MIME 类型；宿主播放边界见 §10 |
| enclosureLength、durationSeconds | 可选，非负整数，分别为字节数和秒数 |

link、imageUrl、enclosureUrl 解析后须满足地址限制。使用 `{{link}}` 必须声明 link 且该行有有效链接。无标题或身份的行跳过并计数，非空列表全部无效时本轮失败。同一批重复 GUID 保留首条有效记录。跨轮按订阅身份和 GUID 更新，不删除本轮缺席文章，不重置已读、收藏或已缓存正文。

## 6. JSON 列表与按需正文

```json
{
  "schemaVersion": 1,
  "id": "org.example.author",
  "version": "1.2.0",
  "name": "作者文章",
  "origins": ["https://api.example.org", "https://example.org"],
  "parameters": [
    {"key": "uid", "label": "作者 ID", "type": "text"},
    {"key": "sort", "label": "排序", "type": "select", "options": ["latest", "popular"], "default": "latest"}
  ],
  "refresh": {"minIntervalMinutes": 30},
  "list": {
    "request": {"url": "https://api.example.org/users/{{params.uid}}/posts?sort={{params.sort}}&page={{page}}"},
    "format": "json",
    "items": "$.data.posts",
    "fields": {
      "guid": {"path": "$.id"},
      "title": [{"path": "$.title"}, {"path": "$.headline"}],
      "link": {"path": "$.permalink"},
      "publishedAt": {"path": "$.created", "unit": "s"}
    }
  },
  "detail": {
    "request": {"url": "{{link}}"},
    "format": "html",
    "fields": {
      "contentHtml": {"selector": "article", "attr": "html", "remove": [".ad", ".related"]}
    }
  }
}
```

detail.fields 只允许 contentHtml、contentText，至少声明一个。已有有效正文直接阅读。缺正文且配置了 detail 时仅在打开文章时请求，同一篇并发打开合并。成功后持久缓存，不自动过期。用户手动清除可重新请求的正文缓存后，下次打开再获取。清理不删除文章记录、已读、收藏或仅由列表提供的正文。失败保留列表摘要、原文入口和重试操作。列表刷新不批量请求详情，空值不得覆盖缓存。未配置 detail 的订阅允许只有标题和链接。

## 7. 动态网页与人工交互

```json
{
  "schemaVersion": 1,
  "id": "org.example.events",
  "version": "1.0.0",
  "name": "活动公告",
  "origins": ["https://example.org"],
  "list": {
    "request": {
      "engine": "webview",
      "url": "https://example.org/events",
      "waitFor": {"selector": ".event a[href]", "minCount": 1, "timeoutMs": 15000}
    },
    "format": "html",
    "items": ".event",
    "fields": {
      "title": {"selector": "a"},
      "link": {"selector": "a", "attr": "href"}
    }
  }
}
```

waitFor.selector 必填，使用文档级 CSS。minCount 为正整数，默认 1。timeoutMs 为 1000 至 30000 的整数，默认 15000。从导航开始计时，目标文档提交后先执行 actions，再检查最终 waitFor。所有动作与最终等待共用该期限。达标后获取 DOM 快照，交给 §5 的解析器。超时必须失败，禁止返回旧页面。Android 后台及应用退出后延后执行，Windows 最小化且仍在运行时允许低频串行执行，无可见窗口时只记录待处理交互。

下面是展开文章正文的完整 request 示例。

```json
{
  "engine": "webview",
  "url": "{{link}}",
  "actions": [
    {"type": "waitFor", "selector": "article details"},
    {"type": "expand", "selector": "article details"},
    {"type": "scroll", "distance": 600}
  ],
  "waitFor": {"selector": "article details[open] .body", "timeoutMs": 15000}
}
```

每次导航最多 5 个动作，每个动作仅允许表中字段。禁止循环、任意点击、表单提交、修改账户和自动操作验证页面。检测到需要人工操作时立即暂停动作队列。

| type | 其余必填字段 | 行为 |
| --- | --- | --- |
| waitFor | selector | 等待当前主文档至少一个匹配节点 |
| scroll | distance | 向下滚动 1–2000 个 CSS 像素，整数，单次导航累计最多 5000 |
| expand | selector | 必须唯一匹配原生 details 元素，设置 open，已展开视为成功。目标缺失、歧义或类型不符时报告动作失败 |

requiresLogin 为 true 时，首次使用引导用户在目标站点手动登录，已有有效会话则直接复用。同一插件同一站点的多个订阅共享登录状态，其他插件与应用内普通浏览器不得访问。平台不支持隔离时明确提示该端点不可用。会话留在本机，宿主允许用户清除。

遇到登录或人机验证，由宿主标记“需要操作”，用户可在前台手动完成或取消。恢复时须重新检查目标来源、等待条件与业务解析结果。关闭窗口、存在 Cookie 或非空页面都不能单独证明成功。禁止自动处理挑战、导出浏览器凭据或将其注入普通 HTTP 请求。HTTP 端点需要登录时提示作者改用 WebView，禁止静默升级执行权限。

WebView 不向插件提供原生操作接口、下载、弹窗或设备权限。每个插件使用独立浏览器配置，允许同插件下多个订阅复用站点登录态。宿主预检来源的公网解析结果，并对平台可见的导航、资源请求与最终文档执行来源检查。浏览器自行建立连接，宿主无法像 HTTP 传输那样固定每个子请求的实际 IP。请仅安装可信插件。正文另行清洗，删除脚本、事件属性、表单、嵌入文档和危险样式，重写相对地址。自动加载的图片及媒体同样受限。外部原文由用户明确打开。

## 8. 分发、更新和错误

单插件支持粘贴、导入本地文件和订阅 HTTPS 直链。直链的 URL 路径须以 `.json` 结尾，查询串不计入后缀。GitHub 请使用指向分支的 Raw 文件链接，如 `https://raw.githubusercontent.com/OWNER/REPO/main/news.json`。单插件链接只发布一个完整插件。仓库索引见 §9。标准 JSON Feed 仍按其自身格式识别。

更新地址由用户安装时绑定，插件不能自行更换。链接安装默认开启每日自动检查，可关闭。只有同 id、更高版本、校验通过、参数兼容且权限未扩大的文件可自动生效。新增来源、启用 WebView、将其用于新端点、开启登录或新增动作类型须重新确认。相同版本内容变化提示发布异常。更新失败沿用已安装版本。插件升级不得改变既有文章的 GUID 语义。

WebDAV 同步包含每个已安装插件当前版本的完整 JSON、公开安装地址及关联订阅参数。本地文件和粘贴安装的插件也能随快照恢复，无需原始文件或发布站在线。新设备先校验清单并汇总展示来源与权限，用户确认后方可启用。拒绝或暂缓时保留订阅关系，不发起插件请求。登录态、Cookie、私密链接和设备授权不随快照迁移。

宿主可延后或合并请求。限流、服务不可用、人工操作、离线、超时、规则失配和格式不兼容须可区分。遇到 429 必须暂停该主机请求，尊重 Retry-After。插件无法覆盖用户的网络偏好、主机冷却和宿主并发上限。失败不清空历史，不将错误页写成文章。

## 9. 插件仓库 index.json

仓库作者发布一个独立的 UTF-8 JSON 索引，用户从“信息源 → 导入 → 插件仓库”订阅路径以 `/index.json` 结尾的 HTTPS 直链。根据内容区分索引、插件与 JSON Feed，不能仅凭文件名判断。以下索引引用 §1 和 §6 的两个插件。

```json
{
  "schemaVersion": 1,
  "type": "wepseed-plugin-index",
  "name": "示例订阅合集",
  "plugins": [
    {"id": "org.example.books", "name": "书单", "url": "./books.json"},
    {"id": "org.example.author", "name": "作者文章", "url": "./author.json"}
  ]
}
```

示例中的顶层字段和条目字段均必填。schemaVersion 与 type 固定如上，name 为非空展示名，plugins 是允许为空的数组。条目 id 遵守 §2，仓库内唯一。url 可以是绝对 HTTPS 直链或相对最终索引地址的路径，解析后必须满足 §8 的单插件链接要求。禁止嵌套索引。索引沿用 §2 的文件大小、重复键及未知键限制。索引和插件下载均须执行公网地址与重定向检查，下载地址独立于内容来源 origins。

订阅仓库只获取目录。用户选择条目后才下载清单，核对 id，展示实际发布地址和清单权限，由用户确认安装。版本与权限以插件文件为准。安装完成后绑定该插件直链，按 §8 独立自动更新。

目录默认每日检查，也可手动刷新。无效更新保留上次有效目录。新增条目不自动安装，条目更换链接须经用户确认才能重新绑定。条目下架或用户移除仓库均不卸载插件、不退订内容、不解除已确认的单插件更新绑定。

## 10. 宿主媒体播放

媒体是文章的属性，而非额外的列表或详情执行器。声明 `mediaType: {"value":"audio"}` 或 `{"value":"video"}`，由 `enclosureUrl` 提供媒体文件地址，`enclosureMime`、`enclosureLength`、`durationSeconds` 为可选提示；`imageUrl` 仍是独立封面，`link` 仍是原文入口。例如：

```json
{
  "schemaVersion": 1,
  "id": "org.example.music",
  "version": "1.0.0",
  "name": "音乐",
  "origins": ["https://example.org"],
  "list": {
    "request": {"url": "https://example.org/tracks.json"},
    "format": "json",
    "items": "$.tracks",
    "itemsMode": "entries",
    "fields": {
      "guid": {"path":"$.key"},
      "title": {"path":"$.value.title"},
      "link": {"value":"https://example.org/music/"},
      "mediaType": {"value":"audio"},
      "enclosureUrl": {"path":"$.key","urlTemplate":"https://example.org/music/{{value}}"},
      "enclosureMime": {"value":"audio/mpeg"}
    }
  }
}
```

若 tracks 为 `{"rain.mp3":{"title":"雨声"}}`，输出的 GUID 为 rain.mp3，媒体地址为 https://example.org/music/rain.mp3。插件清单不能提供播放器代码、自定义 JS、任意 HTML 嵌入、网络代理配置或额外请求头。媒体字段没有原生播放权限时仍可保留标题和链接供阅读；宿主不得通过不受约束的客户端自动尝试播放。

用户选择播放后，宿主校验订阅、来源及重定向，通过仅当前会话可用的本机地址转发流式字节和 Range 请求。音视频无需整文件下载。播放格式取决于系统解码器，v1 面向音视频直链，网页及播放列表请使用 link。停播或撤销授权后关闭连接。
