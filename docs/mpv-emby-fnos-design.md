# mpv 统一接入 Emby 与飞牛影视的软件架构及实现方案

首发平台为 Linux x86-64 桌面版 mpv。预览版已完成模拟服务回归，飞牛 NAS 真机兼容性待验收。

预览版把共享入口放在既有 `scripts/emby/` 中，沿用脚本名以兼容旧的快捷键和脚本消息。飞牛适配器是 `fnos.lua`，统一入口消息是 `script-message-to emby media-library <语言>`。本版实现了账号管理、Linux 凭据库恢复、同源原画、媒体库与海报窗口。飞牛云登录、额外认证、跨源中继与预签名链接仍按兼容性验证阶段推进。 [飞牛适配器](../src/common/scripts/emby/fnos.lua) · [模拟 NAS 验证](../tests/verify-fnos.py)

## 1. 设计结论

在现有 `mpv.config` 的 Lua 扩展中实现统一的「媒体库」入口。播放器空闲或正在播放时，用户都可以点控制栏里的媒体库按钮，选择 Emby 或飞牛影视，登录后浏览、搜索、续播和选集。两种服务共用界面与播放队列，各自负责登录、媒体查询、原画取流和进度回传。

现有 Emby 第二版充当迁移基线。它已经具备账号列表、OSD 媒体库、Python 海报窗口、同源直放及播放进度同步。首版保留现有用法，把当前实现抽成 Emby 适配器，再增加飞牛适配器。mpv 本体沿用现有的 Lua、OSC 和网络接口，交付沿用 `mpv.config` 的配置包。 [Emby 使用说明](../README.md) · [Emby 脚本](../src/common/scripts/emby/) · [配置包构建](../build.js)

首版覆盖账户登录、记忆、媒体库列表、搜索、继续观看、电影与按季选集、可协商的原画直放、已支持的文本字幕、服务端进度回传和链接粘贴。飞牛云账号、跨源 STRM、转码和需要中继的 HLS 作为独立兼容项，按实测结果推进。索尼 Android TV 的官方客户端和 Dolby Vision 输出是独立的验证环境；桌面接入验收以原始流、媒体配置和渲染结果为准。

参考会话的可见预览提出了飞牛链接接入和 Emby 体验一致的目标。当前工作区没有读取该会话完整答复的接口。本方案以本地实现与可复核的公开源码为依据。 [参考会话](chatgpt-conversation://6b0ccce3-1574-83ea-9611-e50ac637c6b8)

## 2. 控制栏入口与登录体验

控制栏固定提供一个「媒体库」按钮，放在播放列表或菜单按键旁。有账号时显示服务名与最近使用的账号，首次打开直接显示「添加服务器」。已登录的用户点同一按钮进入上次账号的片库，也可以切换账号、注销或忘记账号。点击按钮和使用键盘进入同一个流程。

```text
首次点击「媒体库」

  服务             [ Emby ▾ ]    可切换为「飞牛影视」
  服务器地址       [ https://nas.example.net:端口 ]
  用户名           [                            ]
  密码             [ ••••••••                   ]
  [✓] 记住地址和用户名
  [ ] 下次自动登录（使用系统凭据库）

                  [ 返回 ]  [ 登录 ]

再次进入

  [ 继续观看 ] [ 搜索 ] [ 分类 ] [ 粘贴媒体链接 ]
  [ 切换账号 / 添加服务器 ]
```

- **uosc** 在 `controls` 里加 `command:video_library:script-message-to media_library open?媒体库`，使用当前图标字体已有的 `video_library`。简体和繁体打包时 `build.js` 会覆盖 `uosc-controls`，因此在构建模板和英文配置的默认控件串都加入口，并检查三种语言的成品。 [uosc 控件定义](../src/uosc/script-opts/uosc.conf#L29) · [构建语言模板](../build.js#L15)
- **ModernZ 和 ModernGlass** 各加一个可点击的控制栏元素，复用现有按钮绘制、鼠标事件和布局逻辑。正常窗口、空闲窗口和常用宽度下都能进入。窄窗口把同一入口合入控制栏菜单。两份主题各自调用相同命令，连接和账号状态由公共脚本维护。 [ModernZ 按钮](../src/modernz/scripts/modernz.lua#L3397) · [ModernGlass 按钮](../src/modern_glass/scripts/modernz.lua#L6113)
- **右键菜单和键盘** 增加「打开 → 媒体库」，三个语言版本指向同一控制器。保留 `Ctrl+Alt+E` 作为 Emby 快捷入口、`Ctrl+Alt+B` 作为 Emby 海报入口，并让旧 `script-message-to emby open <locale> [posters]` 转发到新控制器。共享脚本目录名使用 `media_library`，绑定和脚本名一致。 [现有入口](../src/input.conf#L19)
- **实现方式** 把登录画面做成单页可操作的 OSD 菜单，选中地址或用户名打开输入，提交后回到同一画面。密码复用现有 Emby 的掩码输入组件，避免进入控制台历史。初始焦点放在第一个缺失字段，鼠标和方向键均可完成操作，完成必填项后可直接回车登录。返回、取消或重新打开时释放临时按键，清空密码，保留已填的地址和用户名用于重试。登录中的请求可取消，切换服务后的旧请求结果应被忽略。 [现有掩码组件](../src/common/scripts/emby/main.lua#L116)
- **反馈** 登录成功直接进入片库。地址格式、TLS、连接超时、账号认证失败、权限不足和版本认证不兼容各用简短错误提示。自动登录失败时回到该账号的登录表单，焦点落在密码，用户只需一个步骤恢复会话。

## 3. 模块架构

```mermaid
flowchart LR
    UI[mpv 控制栏 / OSD / 快捷键] --> C[媒体库控制器]
    Posters[本机海报窗口] --> C
    C --> A[账号与当前会话]
    A --> D[本地账号档案]
    A --> K[系统凭据库]
    C --> P[统一媒体服务接口]
    C --> Q[播放与进度控制]
    Q --> P
    Q --> M[mpv 加载原画与字幕]
    P --> E[Emby 适配器]
    P --> F[飞牛影视适配器]
    E --> H[异步 HTTP 传输]
    F --> H
```

实现落点在 `src/common/scripts/media_library/`，由 `main.lua` 注册公共入口。先经老快捷键跑通 Emby 回归，再开放飞牛入口。

| 模块 | 职责与现有代码迁移 |
| --- | --- |
| `main.lua`、`ui.lua` | 让 Emby OSD 的账号列表、详情和选集使用统一模型，保留 uosc 与 `mp.input` 两种菜单路径。登录、切换和取消由同一控制器协调。 |
| `profiles.lua` | 从 Emby 档案模块迁移读写，增加服务类型、最近账号、凭据引用、自动登录开关和迁移版本。 |
| `http.lua` | 抽取现有异步请求、取消、超时、出入参边界和错误处理。认证头、请求正文和服务端返回码由适配器解释。现有平台 HTTP 后端行为先保持一致。 |
| `providers/emby.lua`、`providers/fnos.lua` | Emby 原有接口移入适配器。飞牛单独实现端点、鉴权、字段单位、取流和兼容版本差异。 |
| `playback.lua` | 共用现有 Emby 的队列、短暂加载钩子、字幕和播放事件。服务端协商、进度格式和播放方法由适配器提供。 |
| `library/` | 海报窗口先走现有 Emby 路径。新一阶段复用静态界面和回环会话协议，由公共控制器返回标准化数据；飞牛和 Emby 界面一致。 |

### 适配器契约

以下是逻辑接口。具体 Lua 回调沿用现有异步风格，每个调用返回取消句柄。列表分页由服务返回 `next_cursor`；上层以 `id` 去重，保留搜索结果时记录当前滚动位置和筛选。

| 方法 | 输入与输出 |
| --- | --- |
| `normalize_address` | 用户录入的服务器地址 → 保留端口与反代前缀的 `base_url`。Emby 的 `/emby` 路由按现有规则处理，飞牛由自己的适配器解释。 |
| `login`、`restore_session`、`logout` | 以用户名和密码建立会话，或以已存令牌探测当前用户并恢复会话。返回规范化 `user_id`、会话和能力。注销优先清本地会话，服务端注销按服务能力执行。 |
| `list`、`get_item`、`list_episodes` | 查询分类、继续观看和搜索的列表，获取详情并按季选集。标准字段包含媒体 `id`、类型、标题、版本、图片引用、时长和续播秒数。 |
| `resolve_link` | 解析已支持的同源条目页链接并生成媒体 `id`；需要登录时先返回待登录状态。 |
| `prepare_playback` | 输入媒体 `id`、版本和请求的续播秒数。返回直放 URL、认证策略、实际续播点、字幕、可 Seek 状态及服务端会话引用。 |
| `report_playback` | 接受载入、进度、暂停、跳转、停止等播放器事件，适配器依服务能力合并并转换为对应 API 请求。 |

业务层以秒保存时长和播放位置，服务端 ID 使用原始字符串。Emby 的 `PositionTicks` 在适配器边界以每秒 10,000,000 ticks 转换。飞牛进度字段及单位以选定版本的响应和真机回读为准，禁止直接复用 Emby 的单位。播放计划和回报会话仅保存在进程内存中。

## 4. 账号记忆和授权

标准账号档案包含 `profile_id`、`provider`、`base_url`、`username`、`device_id`、`last_used_at`、`auto_sign_in` 和可选 `credential_ref`，以 `provider + 规范化服务器地址 + 用户名` 区分。同一台 NAS 上的 Emby 和飞牛会话独立。地址允许主机名、IPv4、带方括号的 IPv6、端口和反代前缀。完整地址按原协议使用，裸地址先以 HTTPS 补全并允许用户编辑。

- **默认记忆** 仅保存地址、用户名与最近账号，当前登录态留在内存，播放器退出后重新登录时自动填好前两项。用户可以关闭账号记忆。
- **自动登录** 是可选项，Linux 使用系统 Secret Service 保存会话令牌，档案只保存引用。仅在用户点击媒体库时尝试恢复该账号。401 或服务端明确报告过期时清除令牌并回到密码输入；超时或 TLS 错误保留令牌，以便网络恢复后重试。系统凭据库缺失、锁定或保存失败时仍允许手动登录，界面明确提示当前只记住账号。其他桌面平台可接已有系统凭据接口。
- **迁移、忘记和并发** 首次读取 `~~/emby-profiles.json` 导入 Emby 地址、用户名与旧设备 ID，保留源文件用于迁移恢复。新档案版本在成功落盘后才记录迁移完成，重复启动按账号标识去重。用锁保护读取、合并和原子替换，避免两个 mpv 进程丢失账号更新。忘记账号时删除档案及对应凭据引用。删除失败应允许重试，失效的账号即使尚有待清理的凭据也不得自动登录。 [旧档案结构和写入](../src/common/scripts/emby/profiles.lua#L6)
- **传输与日志** HTTPS 连接校验证书。内网仅提供 HTTP 的服务器可由用户按连接明确选择。密码只用于当次登录，额外记忆的会话令牌仅写入系统凭据库。密码、Cookie、令牌和签名查询串排除在日志、播放历史、命令行和海报窗口之外，界面复制链接时提供脱敏摘要。在跨源跳转前丢弃账号认证信息。Emby 现有同源直放已经限制重定向，扩展时延续这一行为。 [现有请求实现](../src/common/scripts/emby/api.lua#L58) · [Emby 同源播放设置](../src/common/scripts/emby/playback.lua#L82)

## 5. Emby 和飞牛的接入路径

### Emby

继续使用 `POST /Users/AuthenticateByName` 获得 `AccessToken` 和用户 ID，分类、搜索、续播沿用现有用户媒体库 API。播放前请求 `/Items/{id}/PlaybackInfo`，选择可直放的原始媒体源，再用同源流及文件级授权头加载。用 `/Sessions/Playing`、`/Progress`、`/Stopped` 对应启动、进度和停止。迁移过程中保持用户原有的季队列、字幕、本地媒体和远程观看记录行为。 [Emby 登录文档](https://dev.emby.media/doc/restapi/User-Authentication.html) · [现有播放协商](../src/common/scripts/emby/playback.lua#L55) · [现有进度回传](../src/common/scripts/emby/playback.lua#L192)

### 飞牛影视

按飞牛适配器单独实现，首个支持配置是通过用户录入的 NAS 地址访问自有飞牛影视实例。飞牛协议与播放链路以 `QiaoKes/fntv-electron` 的 `release` 分支为主参考，固定核对提交 `d7f246f`。下列接口是建立测试样本的起点，服务器响应结构、登录要求和实际取流方式由版本验证确定。 [上游固定版本](https://github.com/QiaoKes/fntv-electron/tree/d7f246f122946c16084d1cdf5c97f444a60129d9)

| 功能 | 开源实现里观察到的接口 | 移植决策 |
| --- | --- | --- |
| 登录和会话 | `POST /v/api/v1/login`、`GET /v/api/v1/user/info`，另有注销接口。上游也有用授权码换令牌的 `POST /v/api/v1/auth` | 首版验证 NAS 用户名密码登录。由 `providers/fnos.lua` 处理返回结构、状态码与会话。OAuth 和访问码按服务器要求另行验证。若当前版本需要尚未获得的接入授权，提示认证不兼容。 |
| 浏览、搜索、剧集 | `POST /v/api/v1/item/list`、`GET /v/api/v1/episode/list/{id}` | 将电影、剧集、季和集映射到统一模型。列表筛选、搜索和续播按真实服务器响应记录契约，服务端缺少某个能力时相应入口显示说明。 |
| 播放协商 | `POST /v/api/v1/play/info`、`POST /v/api/v1/play/quality`、`GET /v/api/v1/stream/list/{itemGuid}`；另有 `/v/api/v1/media/range/{mediaGuid}` 和 `/v/api/v1/stream` 路径 | 以真实协商响应决定原画流路径与授权方式，分别保留条目 GUID、媒体版本 GUID 和会话引用。首版选择可验证同源直放或服务器授权的独立直链，并测试 Range、Seek 和字幕。 |
| 播放回报 | `POST /v/api/v1/play/record` 和 `/v/api/v1/item/watched` | 先验证续播和停止进度的语义。播放完成以服务端规则及正常片尾事件为准，网络提前 EOF 保留为续播点。 |

[fntv-electron 接口定义](https://github.com/QiaoKes/fntv-electron/blob/d7f246f122946c16084d1cdf5c97f444a60129d9/src/modules/fn_api/api.ts#L134) · [AniBox 飞牛客户端](https://github.com/FNOSP/AniBox/blob/a5a596d3991c17f95dc105578fbf964d8c6d4fa6/proxy/pkg/fnapi/api.go#L155) · [AniBox 鉴权依赖说明](https://github.com/FNOSP/AniBox/blob/a5a596d3991c17f95dc105578fbf964d8c6d4fa6/src-tauri/src/authx.rs#L1)

上游的 Electron 应用启动独立 mpv 进程并控制队列。适配时将它的媒体版本选择、续播和进度回传语义接到当前 mpv 的 Lua 事件。上游进度监控将当前播放位置和时长取整为秒，写入 `ts`、`duration`，并额外计算百分比。飞牛适配器据此制作请求样本，再在 NAS 上回读验证。需要中继的流可参考上游 Go 代理的设计，用短期会话授权限定媒体条目，并按 NAS 和外部直链分别处理 Cookie。首版的同源直放直接使用当前 mpv 网络接口。 [上游队列实现](https://github.com/QiaoKes/fntv-electron/blob/d7f246f122946c16084d1cdf5c97f444a60129d9/src/modules/players/impl/mpv.ts#L35) · [进度采样](https://github.com/QiaoKes/fntv-electron/blob/d7f246f122946c16084d1cdf5c97f444a60129d9/src/modules/players/impl/mpv.ts#L368) · [中继会话](https://github.com/QiaoKes/fntv-electron/blob/d7f246f122946c16084d1cdf5c97f444a60129d9/src/modules/proxy/internal/logic/api/session.go#L47) · [取流凭据隔离](https://github.com/QiaoKes/fntv-electron/blob/d7f246f122946c16084d1cdf5c97f444a60129d9/src/modules/proxy/internal/logic/api/playvideo.go#L80)

### 粘贴媒体链接

统一入口提供「粘贴媒体链接」，根据链接类型给出可见预览，并决定能否回传进度。

| 用户粘贴的链接 | 处理流程 |
| --- | --- |
| Emby 或飞牛影视条目页 | 将来源与已保存服务器匹配，交由对应适配器解析条目 ID。要求先完成该服务登录，再查询详情、协商和加载。首版只接受有真实样本和测试覆盖的 URL 形式。 |
| 已授权的 HTTP(S) 视频直链 | 支持交给 mpv 播放。预签名 URL 保持原始字节，避免二次编码。若存在账号和可确认的条目关系，才启用续播与回传。带凭据的查询串进入短期内存代理路径，由代理处理范围请求和日志脱敏，代理就绪前提示此类链接暂不可用。 |
| 云登录入口、分享页、第三方 STRM | 界面保留原服务选择并说明当前支持范围；要求用户使用已支持的服务器登录方式或提供可直接播放的授权链接。是否支持此类链接按发行版逐项验证。 |

链接解析仅处理 `http` 和 `https`，禁止带用户名密码的 URL，拒绝控制字符。显示用的链接摘要限于主机和安全路径。用适配器复用用户当前授权，勿从网页抓取 Cookie。用于播放的临时路径和真实凭据分别管理。 [外部播放器的直链兼容记录](https://github.com/fu5502/fnos-external-player/blob/ef174cec39e7f460156fbb16467a5b579c645505/README.md#L204)

## 6. 播放与海报窗口

```mermaid
sequenceDiagram
    actor User as 用户
    participant UI as mpv 媒体库
    participant P as 服务适配器
    participant V as mpv 播放控制
    User->>UI: 登录并选择电影或剧集
    UI->>P: 查询详情、续播点和季队列
    UI->>V: 放入内部队列并请求播放
    V->>P: on_load 协商所选媒体版本
    P-->>V: 原画流、认证、字幕、会话
    V->>V: 设置文件级选项并继续加载
    V-->>UI: file-loaded 确认打开
    V->>P: 开始、周期进度、暂停和停止
    P-->>UI: 下一次进入时返回续播点
```

队列使用 `media-library://<generation>/<index>` 这样的进程内引用。`on_load` 只接管本进程发出的队列项。认证头、网络选项、字幕和续播位置设置为文件级属性。登录可独立使用，开启受保护流前沿用现有 `curl-max-redirects` 能力检查。`recentmenu.lua`、原生观看历史和退出记忆需要识别内部引用，避免保存临时 URL 或覆写服务端续播点。当前的 `recentmenu.lua` 已有 Emby 专用过滤。 [现有队列和钩子](../src/common/scripts/emby/playback.lua#L258) · [近期历史过滤](../src/common/scripts/recentmenu.lua#L358)

以 `playlist_entry_id` 和请求代次隔离连续切片、退出和账号切换。异步加载的成功、失败与取消都必须释放 `on_load`。通过 `file-loaded` 才向界面确认播放成功。进度沿用 10 秒节奏并合并暂停与跳转事件。停止前捕获最新位置，每个已载入会话最多完成一次停止回报，失败重试使用同一逻辑事件且适配服务能力。回报失败保留当前播放并给出同步提示。401 只失效对应账号，不能影响另一个服务或套用到新账号。 [现有事件顺序](../src/common/scripts/emby/playback.lua#L303)

海报窗口复用现有 HTML、CSS 和浏览交互。浏览器通过现有 `127.0.0.1` 私有桥接器读取海报和标准化元数据，并提交媒体 ID，由 mpv 控制器完成播放。桥接器使用随机会话密钥，验证 Host 和 Origin，按账号隔离数据，随播放器或账号会话退出关闭。后续统一桥接器通过控制器调用适配器，逐步合并现有 Python 中重复的 Emby 业务查询。 [现有回环校验](../src/common/scripts/emby/library/server.py#L273) · [播放请求桥接](../src/common/scripts/emby/library.lua#L49)

原画链路要求服务端返回原始视频流并能正确拖动进度。HDR10、Dolby Vision P5/P8 等片源在测试时记录原始媒体格式和播放器的实际解码、色彩输出。桌面 `gpu-next` 的 HDR 输出要在支持的图形后端上实测；现有 Linux 便携包默认走 SDL，只用于媒体库、取流和进度回归。Dolby Vision 原始信号输出取决于设备与平台能力，按平台记录验证结果。

## 7. 开源代码采用范围

| 参考项目 | 采用方式 |
| --- | --- |
| 当前 `mpv.config` 的 Emby 实现 | 直接重用账号列表、输入、播放队列、加载钩子、播放事件和海报窗口。先抽公共层，再替换调用方。 [当前 Emby 模块](../src/common/scripts/emby/) |
| `QiaoKes/fntv-electron`，GPL-3.0 | **飞牛接入的主参考。** 按上游的 API、取流与进度语义独立实现 `providers/fnos.lua`，复用本项目的 mpv 会话和控制栏。上游的 Go 代理作为需要中继时的参考。 [上游文档](https://github.com/QiaoKes/fntv-electron/blob/d7f246f122946c16084d1cdf5c97f444a60129d9/README.md) · [许可](https://github.com/QiaoKes/fntv-electron/blob/d7f246f122946c16084d1cdf5c97f444a60129d9/LICENSE) |
| `QiaoKes/fntv-mpv-config`，仓库 MIT | 上游配套的 mpv 配置与插件管理，可参考它的插件配置方式。若采用配置片段，逐文件确认许可并保留声明。实际登录按钮沿用本设计的三套主题和公共控制器。 [文档](https://github.com/QiaoKes/fntv-mpv-config/blob/7375126708b597d0fc3e829ce3d712d4a95f1153/README.md) · [许可](https://github.com/QiaoKes/fntv-mpv-config/blob/7375126708b597d0fc3e829ce3d712d4a95f1153/LICENSE) |
| Yaozhil/mpv-Yaozhi，MIT | 延续此前 Emby 调研所采用的播放器内媒体库交互。若后续采用具体代码，保留 MIT 版权与许可文本，并以当前 mpv Lua 接口为准。 [固定版本许可](https://github.com/Yaozhil/mpv-Yaozhi/blob/89d8774c4a38f9a3f7ad9efff1cf14dbeacd37a9/LICENSE.md) |
| `fu5502/fnos-external-player`，MIT | 优先移植适用的直链处理和 URL 编码边界，先用含 `%2B`、`%3B` 等的样本验证。只摘取可独立审查的逻辑并带上许可。控制栏和接入由本地模块完成，部署沿用已有 NAS 和客户端配置。 [直链编码源码](https://github.com/fu5502/fnos-external-player/blob/ef174cec39e7f460156fbb16467a5b579c645505/src/fn_stream_server.py#L179) · [许可](https://github.com/fu5502/fnos-external-player/blob/ef174cec39e7f460156fbb16467a5b579c645505/LICENSE) |
| `YUME-0721/fnys-mpv`，GPL-3.0 | README 明确说明基于 `fntv-electron` 二次开发。用于核对分支行为，飞牛协议和播放器对接首先比对上游。 [项目来源说明](https://github.com/YUME-0721/fnys-mpv/blob/d34bd17134c4e955881375197c773a57c9319ed6/README.md#L6) |
| `FNOSP/AniBox`，AGPL-3.0 | 作为另一套客户端实现，用于交叉验证鉴权要求与播放回报。 [AniBox 进度实现](https://github.com/FNOSP/AniBox/blob/a5a596d3991c17f95dc105578fbf964d8c6d4fa6/src/hooks/usePlaybackProgress.ts) |
| `QiaoKes/fnproxy`，GPL-3.0 | 用作 Jellyfin 兼容代理的对照，帮助识别两套 API 的语义差异。默认部署采用直接连接 NAS 的适配器，减少服务和凭据管理成本。 [固定版本说明](https://github.com/QiaoKes/fnproxy/blob/ea4a1a0b3de3b543659adcbc7362c3e5f371589c/README.md) |

## 8. 实施顺序与验收

| 阶段 | 交付与通过条件 |
| --- | --- |
| 1. 抽出公共入口 | 三个主题的实际控制栏都可点击，覆盖空闲、有视频和窄窗口。旧 Emby 快捷键、右键菜单和第二版海报均可用。重跑 Emby 登录、原片、外挂字幕、停止回传和不同进程续播，覆盖季队列、搜索、分页和海报窗口。 |
| 2. 统一账号与登录 | 首次四个字段可用鼠标和键盘完成；默认重开时记住地址与用户名；勾选自动登录后重开可恢复令牌。覆盖令牌过期、系统凭据库锁定、网络断开、取消后旧回调、注销、忘记账号、旧档案重复迁移及两个进程同时保存。确认密码在画面和历史中始终掩码，进程参数和日志中无凭据。 |
| 3. 飞牛原画闭环 | 先用脱敏接口样本验证列表、权限、版本响应、分页和错误处理，再使用真实 NAS 普通用户账号验证。记录 fnOS、影视应用和 mpv 版本。至少验证登录、电影和分季剧集、原画直放、可拖动、文本字幕、停止回传、换客户端复查续播，以及两个服务同名账号的会话隔离。 |
| 4. 链接与海报对齐 | 用 emby、飞牛同源条目链接和有效直链验证识别、登录跳转、回报归属以及过期提示。回归非法 URL、凭据跨源、签名 query 保真、`Range` 206、播放失败确认和海报焦点恢复。Linux x86-64 配置包校验三个主题和三套语言。 |

从 `/workspace/scratch` 的现有 Emby 真机、第二版 UI、分页测试脚本提取可复用断言，飞牛新增独立的响应契约样本和真机验收记录。合并前验证本地文件、普通 HTTP URL 和原有快捷键。飞牛兼容列表只有在普通账号成功登录、原画播放、Seek 和跨客户端回读进度后才标为已支持。这份设计完成了源码对照，飞牛的真机登录与播放测试随实现阶段执行。
