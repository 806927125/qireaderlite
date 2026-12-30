# 轻阅 QingYue（轻阅 Lite）

> iOS 原生阅读客户端：**导入一个书源 JSON，就能读小说、漫画和短剧影视**。
> 规则引擎、阅读器界面、站方脚本语义全部对齐 Legado（阅读）与柴阅，本地运行、不需要账号。

| 关键事实 | 值 |
| --- | --- |
| 显示名 | 轻阅（App 内关于页称「轻阅 Lite」），产物 `QingYue.app` / `QingYue.ipa` |
| 版本 | 3.6；**build 号 = CI run_number**（当前 1077） |
| Bundle | App `com.qireaderlite.app`／Widget `com.qireaderlite.app.widget`／Share `com.qireaderlite.app.share` |
| App Group | `group.com.qireaderlite.shared` |
| 最低系统 | iOS 26.0（本地构建需 Xcode 26） |
| 规模 | 宿主 267 个 Swift 文件 ≈ 5.7 万行；引擎包 902 个 ≈ 19.8 万行；门禁 162 条 + 58 个变异脚本 + 47 组 Swift 原生层真跑；`docs/` 68 篇文档 |
| 三条阅读通路 | 小说（原生分页）／漫画（图片流）／短剧影视（AVPlayer 流播） |
| 隐私 | 纯本地：无账号体系，数据只落在本机与你自己填的 WebDAV |

**目录**

- [一、这是什么](#一这是什么)
- [二、现在能做什么](#二现在能做什么)
- [三、怎么做的（架构）](#三怎么做的架构)
- [四、仓库结构](#四仓库结构)
- [五、构建与出包](#五构建与出包)
- [六、门禁与测试](#六门禁与测试)
- [七、书源生态](#七书源生态)
- [八、已知限制](#八已知限制)
- [九、许可与来源](#九许可与来源)
- [十、参考文档](#十参考文档)

---

## 一、这是什么

轻阅是一个**纯本地的 iOS 阅读器**，用 SwiftUI 写成，目标只有一个：让「书源」这种生态在 iPhone 上真正好用。

- **书源即生态**：支持导入并执行 Legado / 阅读书源 JSON。站方脚本能用的 API 基本齐备（`java.*`、`source.*`、`cookie.*`、`cache.*`、`book.*`、`chapter.*`），规则语法覆盖 Jsoup/CSS、XPath、JSONPath、正则、`@js:` / `<js>`、`&&` / `||` / `%%`、`{{...}}` 模板、`##` 替换。
- **引擎不是壳**：仓库内自带 Swift Package `LegadoEngine`（柴阅 Chaiyue 源码移植 + 宿主门面），规则求值、脚本宿主、分页内核都在仓库里，不是远程服务。
- **阅读体验是自己写的**：文字阅读器（分页/翻页/排版/主题）、漫画阅读器（图片流/手势）、短剧影视播放页（选集/多线路/预取）都在本仓库内实现。
- **不绑定任何服务**：没有账号墙、没有远程统计；可观测性只落在本机（诊断时间线 / 引擎日志）；备份走你自己的 WebDAV。

## 二、现在能做什么

### 2.1 书源、登录与「让书源活着」的工具箱

- **导入**：粘贴文本、文件、链接、二维码；支持订阅远程 JSON 直链（超过 24 小时自动刷新，也可手动刷新）；导入时区分**新增 / 更新 / 未变化**，并给出差异。
- **管理**：启用停用、搜索与发现开关、分组、变量、搜索、编辑、分享、删除、批量选择与导出、二维码分享；书源市场与书源体检。
- **诊断（这层的价值最大）**：
  - 书源测速（并发上限 4，按延迟排序、颜色区分状态）；
  - 单源全链路测试（搜索 → 详情 → 目录 → 正文）；
  - 「测书源 / 调试」模块：JS 控制台、系统日志、诊断时间线、五阶段原始响应、可复制测试报告；
  - 引擎自检、网络自检、HTTP 明文站检查、**站方能力审计**。
- **登录**：动态求值 `loginUi` / `loginUrl`，内置浏览器、验证码图片、Cookie 回收与持久化、登录态检测、登录头形态管理（头表 / 头部行 / 裸凭据）、日志脱敏、站方变量逐项操作、线路与 401 鉴权引导；登录相关操作**强制串行**（曾因并发导致登录态被覆盖）。
- **变量与凭据**：书源变量与站方变量分槽管理，记忆策略有通则；凭据落 Keychain（`login-keychain-persistence` 门禁守着）。
- **AI 修源 / AI 生成书源**：规则体检、场景化改写、书源生成与说明文档，AI 走可切换后端（DeepSeek 等）。
- **线路调度**：站方多线路自动测速选快线、失败冷却与熔断，线路故障时自动切换并提示。

### 2.2 三条阅读通路

- **小说（文字）**：移植自柴阅的原生分页阅读器；支持 7 种翻页样式（仿真 / 水波 / 错位 / 滑动 / 滚动 / 无 / 竖排）、字号行距字体亮度、10 个内置主题 + 9 个 `.chaiyuetheme` 主题包 + 自定义主题编辑器、横屏双页、自动翻页、音量键翻页、点击翻页、繁简转换、拼音注音。
- **漫画**：图片流阅读器，带手势翻页与滚动预算控制；章评气泡 / 本章说协议与站方对齐；图片懒加载与取图诊断。
- **短剧 / 影视**：宿主自建播放页（AVKit）——目录选集、播完自动下一集、提前预取下一集、进度写回；另含**红果**短剧 SDK 通路与 **25 个影视源模块**（`VideoModules.json`：beabox / bfzy / chaoliu / duanju-one / ffzy / hanime1 / huangguo / huangguoai / jinguoduanju / missav / modu / sorani / yeguo …），支持分类、搜索、选集、多线路、影视登录。

**阅读之外的配套**：正文净化（内置 5 条 + 自定义规则）、划线批注与批注本、手写批注、批注转换、章内搜索、AI 本章问答与摘要、摘抄卡与年度报告、每日一句、青少年模式与生词本、用眼提醒、朗读（系统语音 / 本地神经语音 / 在线 TTS 源）、本地 TXT 与 EPUB。

### 2.3 书架、发现与搜索

- **书架（终端首页）**：当前在读、继续阅读、快捷入口、最近阅读、完整书库；可从书架**直接开书**，不经过详情页；分组、批量管理（移组 / 私密 / 标记读完 / 删除）、私密书架（Face ID / Touch ID / 系统密码验证）。
- **统计与追更**：今日/本周阅读统计、打卡与热力图；追更支持手动检查与 `BGAppRefreshTask` 后台刷新，本地通知 + 「N 章新」徽章。
- **发现**：只显示启用且带 `exploreUrl` 的书源；分组筛选、置顶、200ms 防抖搜索、列表/网格切换；分类选择、悬浮筛选栏、站方筛选与**平台切换**、上拉加载、登录入口、空结果诊断（分类少也会给站方原话，不误判为「源挂了」）。
- **搜索**：并发搜索全部启用书源并去重、按书源分节、历史 12 条去重置顶、「猜你喜欢」按最近阅读作者在同源搜索。
- **详情页**：目录后台加载 + 诊断、开始/继续阅读、一键换源（章节匹配与进度迁移）、手动选择小说/漫画/视频形态。

### 2.4 设置、备份与系统集成

- **外观**：全局主题（壁纸、强调色）、浅色/深色/跟随系统、开屏配色与开屏动画、液态玻璃通透度、动效设置（120Hz、页面放大转场、滚动闸门，遵循系统「减弱动态效果」）。
- **数据**：WebDAV 备份与恢复（PUT / PROPFIND / GET + Basic 认证，备份 library、sources、subscriptions、UserDefaults），本地导出/导入兜底，加密备份；缓存清理；离线镜像（整本缓存可离线开书）。
- **安全**：应用锁（Face ID / Touch ID / 系统密码，冷启动与回后台加锁，改开关也要验证）；日志脱敏。
- **系统集成**：URL Scheme `qireaderlite`、文件共享（书源 JSON、主题包、CSS/HTML、图片、TXT/EPUB）、分享扩展、灵动岛（锁屏在读状态）、通知中心、快捷指令与 Spotlight、桌面小组件（WidgetKit，读 App Group 快照）。
- **可观测**：诊断时间线、引擎日志、系统日志（无条数上限）、请求/响应抓取、离线诊断包导出。

## 三、怎么做的（架构）

### 3.1 三层结构

```text
宿主 App（QiReaderLite/）          ← 界面、书源管理、播放、存储、备份、系统集成
    ↓  门面（LegadoEngineHost.* 别名，避免与宿主 Book/Chapter 重名）
引擎包（LegadoEngine/，本地 Swift Package）
    ├── ChaiyueEngine / ChaiyueModels      规则引擎与数据模型（柴阅移植）
    ├── ChaiyueReader / ReaderKit / Services  阅读器内核、分页、漫画、主题
    └── LegadoEngine                        宿主门面 + 5 个探针可执行（ChaiyueProbe…5）
```

### 3.2 宿主侧四个自研引擎

| 引擎 | 位置 | 作用 |
| --- | --- | --- |
| 图片纹理引擎 | `Core/ImageEngine.swift` | 像素预算、磁盘缓存、预取去重（漫画图片流） |
| 线路调度引擎 | `Core/HostHealth.swift` | 站方多线路健康表、冷却与熔断、选线 |
| 观测引擎 | `Core/ObsEvent.swift` / `ObsBootstrap.swift` | 事件总线 + 跨域时间线，接帧监控与动效追踪 |
| 动画引擎 | `App/MotionEngine.swift` 等 | 开屏、页面放大转场、动效策略与降级 |

四者都有对应设计文档（`docs/2026-12-2*-*设计.md`），并各自有门禁（`image-engine` / `host-scheduler` / `observability` / `motion-engine`）。

### 3.3 门禁与 CI

- **门禁是硬约束**：162 条 Node 门禁 + 58 个变异脚本（真改源码验证门禁会红）+ 46 组 Swift 原生层真编真跑，全部跑完必须 `EXIT=0`。
- **CI 出 IPA**：推 `main` → `.github/workflows/build-ipa.yml`（macos-26 / Xcode 26.2）→ 引擎 `swift test` + 5 个探针 → 生成 `EngineRevision.generated.swift`（写入完整 40 位 SHA）→ Release 免签编译 → 产出 `QingYue-ipa` 与 `build-log` 两个 Artifact（保留 7 天），并把 IPA 推到独立分支 `ipa-build`（不动 `main`）。
- **build 号即 CI run_number**，所以「装到手机上的版本」与「CI 出的包」永远能对上号。

## 四、仓库结构

```text
.
├── QiReaderLite/                    宿主 App（267 个 Swift 文件）
│   ├── App/                         入口、RootView、主题、开屏、液态玻璃、动效、观测时间线
│   ├── Core/                        138 个核心模块：书源/书籍/存储、SourceService、登录、Cookie、
│   │                                WebDAV、应用锁、追更、书源订阅、离线镜像、AI、影视宿主、
│   │                                图片/线路/观测/动效四引擎、日志与诊断
│   ├── Features/                    书架、发现、搜索、详情、书源、设置、浏览器、
│   │                                Reader（柴阅适配 + 视频）、Video（影视）、Hongguo（红果）、Shortcuts
│   └── Resources/                   资源、ChaiyueThemes.bundle、VideoModules.json、拼音表、离线词典
├── QiReaderLiteWidget/              WidgetKit 桌面小组件
├── QiReaderLiteShare/               分享扩展
├── LegadoEngine/                    本地 Swift Package（柴阅移植 + 宿主门面 + 探针）
├── Config/                          Info.plist、entitlements
├── QiReaderLite.xcodeproj           Xcode 工程（App / Widget / Share 三个 target）
├── scripts/                         本地免签构建脚本
├── test/                            162 条 Node 门禁 + 58 个变异脚本 + Swift 原生层探针
├── docs/                            68 篇：设计文档、书源手册、逐 build 交付说明
├── sources/                         适配与回归用书源 JSON（不打包进 App）
├── tools/ preview/ ios-certificate/ 辅助工具、预览页、签名说明
├── .github/workflows/build-ipa.yml  出 IPA 工作流
├── codemagic.yaml                   Codemagic 云端构建（已签名 / 免签）
├── package.json                     Node 门禁依赖与脚本
└── README.md
```

## 五、构建与出包

### 本地（macOS）

```bash
./scripts/build-ipa.sh      # Release 免签编译，产物 build/QingYue-YYYYMMDD.ipa
```

### GitHub Actions

推送 `main` 或手动 `workflow_dispatch` 触发「出 IPA」；同一 ref 的新任务会取消旧任务。

- Artifact：`QingYue-ipa`（`build/ipa/*.ipa`，保留 7 天）、`build-log`
- 分支直链：`https://raw.githubusercontent.com/806927125/qireaderlite/ipa-build/out/QingYue.ipa`

### Codemagic

`codemagic.yaml` 两个 workflow：`build_signed_ipa`（需在 `ios-certificate/` 配好证书与描述文件，产物 `build/QingYue-signed-YYYYMMDD.ipa`）、`build_unsigned_ipa`（免签）。

### 安装

免签包需自签工具安装；免费 Apple ID 通常每 7 天需重签。改 `PRODUCT_BUNDLE_IDENTIFIER` 后重新签名可与手机已有包共存。

## 六、门禁与测试

```bash
npm install
npm test                  # 等价于 bash test/run-all-gates.sh
```

- **162 条 Node 门禁**覆盖：宿主与引擎契约、柴阅移植契约、登录/书源/状态/Cookie/导入导出、阅读器/漫画/进度/设置/主题/玻璃/动效、文件选择、workflow YAML、Linux 编译门禁、发现页与影视、离线开书、测书源与调试等。
- **变异对照**：`test/mutation-*.sh` 会**临时改源码**，确认对应门禁真的会红；相关目录存在未提交改动时该步会跳过（所以提交前请保持工作树干净）。
- **Swift 原生层**：`test/run-swift-tests.sh` 对 `Core/` 与引擎做 swiftc **真编真跑**；环境没有 `swiftc` 时会明确跳过（不会假装全绿）。
- 常用单项：

```bash
bash test/syntax-parse-gate.sh      # swiftc -parse 扫全部 App 源码
bash test/linux-compile-gate.sh     # Linux 下 swiftc 检查 Core 并链接引擎
python3 test/swift-structure.py     # Swift 结构校验
node test/source-video-player.test.js
```

- **引擎权威测试与探针**（需 macOS；部分探针会访问真实站点）：

```bash
cd LegadoEngine
swift test
swift run ChaiyueProbe     # …Probe2 / 3 / 4 / 5
```

- **平台边界**：Linux 环境没有 JavaScriptCore 与 SwiftUI/UIKit/WebKit，能覆盖 Foundation 层与静态/契约门禁，但**覆盖不到** JS 求值与界面层——完整验证必须靠 CI。

## 七、书源生态

- `sources/` 放**适配与回归用**书源 JSON（不打包进 App）：NovelHub、书山聚合、UAA 四合一、大灰狼聚合 5.9.30 轻阅适配版、禁忌漫画轻阅修复版等。
- `sources/qireaderlite-adapter-patches.json` 是**热更新补丁表**：只改这张表不触发出 IPA（避免每推一条补丁多一个 build）。
- 手册在 `docs/`：`轻阅Lite-书源制作手册.md`、`书源适配手册-规则.md`、`书源支持层设计.md`、`视频源适配手册-2026-12-21.md`。
- 逐 build 的改动与实测结论都写在 `docs/交付说明-build*.md` 与仓库根的 `交接状态.md`。

## 八、已知限制

- 最低 iOS 26.0；完整编译与界面/JS 相关测试需 macOS + Xcode 26，Linux 无法覆盖。
- 书源可用性取决于站点结构与规则本身；仓库提供手册与测试书源，但不保证外部书源长期可用。
- 站方侧客观限制会直接反映到 App：
  - **免登录访问有配额**（部分聚合源每天 3 次），超出后需登录；
  - **短剧接口本身不稳**：实测约四成请求会回「获取内容失败」（每次 4–7 秒），App 已做自动重试；
  - **部分剧集站方回 415「该短剧暂不支持播放（bytevc2 编码）」**，这类集 App 会显示站方原话并提供「下一集」。
- 宿主侧书源 `eventListener` 回调目前只记录日志，未实现业务回调。
- WebDAV 恢复后需重启 App 完全生效。
- 小组件依赖 App Group 快照；重签后未保留 App Group 权限或未打开过 App 时显示引导占位。
- 后台追更由 `BGAppRefreshTask` 调度，非精确定时；本地通知需用户授权。
- 在线朗读源默认为空，需在「朗读设置」中新增或导入 JSON。
- 仓库根目录当前没有 `LICENSE` 文件（见下节）。

## 九、许可与来源

- `LegadoEngine/Sources/Chaiyue*` 是 **GPL-3.0** 的柴阅（Chaiyue）源码：自用不分发不触发 GPL 分发义务；**向外分发二进制或上架需整体以 GPL-3.0 发布并提供对应源码**。
- 宿主门面 `Sources/LegadoEngine` 与宿主 App（`QiReaderLite/`）为项目自写代码。
- 详见 `LegadoEngine/README.md`、`docs/移植-柴阅引擎.md`。

## 十、参考文档

| 文档 | 内容 |
| --- | --- |
| [LegadoEngine/README.md](LegadoEngine/README.md) | 引擎包结构与用法 |
| [docs/轻阅Lite-书源制作手册.md](docs/轻阅Lite-书源制作手册.md) | 从零写一个书源 |
| [docs/书源适配手册-规则.md](docs/书源适配手册-规则.md) | 规则语法与字段规范 |
| [docs/书源支持层设计.md](docs/书源支持层设计.md) | 宿主能力声明与已知缺口 |
| [docs/视频源适配手册.md](docs/视频源适配手册.md) | 影视/短剧书源适配 |
| [docs/柴阅阅读器-宿主接线.md](docs/柴阅阅读器-宿主接线.md) | 阅读器内核与宿主接线 |
| [docs/引擎替换-阅读2.0架构结论.md](docs/引擎替换-阅读2.0架构结论.md) | 引擎架构决策 |
| [docs/2026-12-21-图片纹理引擎设计.md](docs/2026-12-21-图片纹理引擎设计.md) | 图片纹理引擎设计 |
| [docs/2026-12-21-线路调度引擎设计.md](docs/2026-12-21-线路调度引擎设计.md) | 线路调度引擎设计 |
| [docs/2026-12-21-观测引擎设计.md](docs/2026-12-21-观测引擎设计.md) | 观测引擎设计 |
| [docs/2026-12-20-动画引擎设计.md](docs/2026-12-20-动画引擎设计.md) | 动画引擎设计 |
| [ios-certificate/README.md](ios-certificate/README.md) | 签名证书与描述文件 |
| [test/retired/README.md](test/retired/README.md) | 已归档的旧门禁 |
