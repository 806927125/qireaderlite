# 轻阅（QingYue）

轻阅是一个 iOS 原生阅读客户端，界面使用 SwiftUI 编写，可直接导入并执行 Legado / 阅读书源 JSON。书源规则引擎位于仓库内的本地 Swift Package `LegadoEngine`，语义对齐 Legado 3.0，由柴阅（Chaiyue）引擎与阅读器源码移植整合而来。应用支持小说与漫画阅读、书架、发现、搜索、书源管理与订阅、朗读、WebDAV 备份以及桌面小组件。

## 项目概览

| 项目 | 当前实现 |
| --- | --- |
| 显示名称 | 轻阅（关于页称「轻阅 Lite」） |
| Xcode 工程 / Scheme | `QiReaderLite.xcodeproj` / `QiReaderLite` |
| App 产物 | `QingYue.app` |
| Bundle ID | App `com.qireaderlite.app`；Widget `com.qireaderlite.app.widget` |
| App Group | `group.com.qireaderlite.shared` |
| 最低系统 | iOS 26.0 |
| 主界面 | 终端（书架首页）、发现、搜索、设置 4 个标签页 |
| 规则引擎 | 本地 Swift Package `LegadoEngine`（`ChaiyueModels`、`ChaiyueEngine`、`ChaiyueReaderKit`、`ChaiyueReaderServices`、`ChaiyueReader` 及宿主门面） |
| 脚本运行时 | Apple 平台使用 JavaScriptCore；Linux 下为条件编译/桩实现 |

## 主要功能

### 书源与规则引擎

- 导入方式：支持粘贴文本、文件、链接和二维码导入书源；支持订阅远程 JSON 直链，超过 24 小时自动刷新，也可手动刷新。
- 书源管理：导入时区分新增、更新和未变化；支持启用/停用、搜索与发现开关、分组、变量设置、登录、校验、编辑、分享和删除；支持批量选择、导出以及二维码分享。
- 书源诊断：书源测速（并发上限 4，按延迟排序并以颜色区分状态）、单源全链路测试、长按检测登录状态、引擎自检、日志与网络自检、HTTP 明文站检查。
- 规则语义：兼容 Legado / 阅读书源 JSON，支持 Jsoup/CSS 选择器、XPath、JSONPath、正则、`@js:` / `<js>`、`&&` / `||` / `%%`、`{{...}}` 模板、`##` 替换，以及常用 `java.*`、`source.*`、`cookie.*`、`cache.*`、`book.*`、`chapter.*` 等脚本 API。
- 登录支持：动态求值 `loginUi` / `loginUrl`，提供内置浏览器、验证码图片、Cookie 回收、登录态检测、登录头编辑/删除、日志脱敏、站方变量逐项操作，以及线路和 401 鉴权引导。

### 阅读（小说与漫画）

- 文字阅读与漫画阅读：使用移植自柴阅的阅读器；详情页按 `mediaKind` 判定或手动选择小说/漫画（仅对当次生效）。
- 阅读控制：目录、书签、阅读进度与章内偏移持久化；自动翻页与调速条、音量键翻页、点击翻页、横屏双页；支持 `curl`、`wave`、`stagger`、`slide`、`scroll`、`none`、`vertical` 等翻页样式。
- 排版与主题：字号、行距、宋体/苹方/楷体字体、亮度、常亮；10 个内置阅读主题、9 个内置 `.chaiyuetheme` 主题包以及自定义主题编辑器；支持繁简转换。
- 正文处理：内置 5 条正文净化规则并支持自定义（非法正则会拒绝）；支持段评气泡、划线批注与批注面板；退出阅读时提示加入书架。
- 朗读：支持系统语音、本地神经语音和在线 HTTP TTS 源；在线源可在「朗读设置」中新建或粘贴 JSON 导入，并支持定时关闭。
- 本地书籍：支持导入 TXT 与 EPUB 文件（本地来源标识为 `loc_book`）。

### 书架、发现与搜索

- 终端首页（书架）：展示当前在读、继续阅读、快捷入口、最近阅读和完整书库；可从书架直接打开正文，不经过详情页。
- 分组与批量管理：支持新建、重命名、筛选分组，删除分组不删除书籍；支持勾选、移组、私密、标记读完和确认删除。
- 私密书架：使用 Face ID / Touch ID / 系统密码验证，开启后从普通书架隐藏。
- 阅读统计与追更：今日/本周阅读统计、打卡与热力图；追更支持手动检查与 `BGAppRefreshTask` 后台刷新，可发送本地通知，并用「N 章新」徽章提示，打开书籍后消除，首次检查只记录基线。
- 发现：书源列表仅显示已启用且带 `exploreUrl` 的书源，支持分组筛选、置顶、200ms 防抖搜索以及列表/网格切换；榜单页支持分类选择、悬浮筛选栏、站方筛选与平台切换、上拉加载更多、登录入口、空结果诊断等。
- 搜索：并发搜索全部启用书源并去重，结果按书源分节，也可选择单个书源；搜索历史保留 12 条、去重置顶并支持清空；「猜你喜欢」按最近阅读作者在同源搜索，并剔除书架已有书籍。
- 详情页：展示书籍信息，目录后台加载并提供诊断；支持开始/继续阅读、一键换源（章节匹配与进度迁移）、手动选择小说或漫画以及自动加入书架。

### 设置、安全与数据

- 外观：全局主题（壁纸、强调色）、外壳浅色/深色/跟随系统、开屏配色、液态玻璃通透度和动效设置（ProMotion 120Hz、开屏、页面放大转场、滚动闸门等，并遵循系统「减弱动态效果」）。
- 数据与备份：缓存清理；WebDAV 备份（使用 PUT / PROPFIND / GET 和 Basic 认证，备份 library、sources、subscriptions、UserDefaults 等数据），支持二次确认、本地导出/导入兜底；从 WebDAV 恢复后需要重启 App 生效。
- 安全：应用锁支持 Face ID / Touch ID / 系统密码，冷启动和退到后台时加锁，修改应用锁开关本身也需要验证。
- 系统集成：支持 URL Scheme `qireaderlite`、`UIFileSharingEnabled`，可打开书源 JSON/纯文本、`.chaiyuetheme`/zip、CSS/HTML、图片以及 TXT/EPUB 等文件类型；`Info.plist` 开启 `NSAllowsArbitraryLoads` 以兼容 HTTP 明文书源站。
- 桌面小组件：基于 WidgetKit 实现小号和中号尺寸，从 App Group 的 `widget-snapshot.json` 读取最近在读与书架统计；无法读取快照时显示引导占位。

## 仓库结构

```text
.
├── QiReaderLite/                  宿主 App 源码
│   ├── App/                       应用入口、RootView、主题、开屏、液态玻璃、动效等
│   ├── Core/                      书源、书籍、存储、SourceService、登录、WebDAV、
│   │                              应用锁、追更中心、书源订阅、小组件快照、本地书籍等
│   ├── Features/                  书架、发现、搜索、详情、书源、设置、浏览器、
│   │                              阅读（Chaiyue 适配）等界面
│   └── Resources/                 资源文件与 ChaiyueThemes.bundle（9 个 .chaiyuetheme）
├── QiReaderLiteWidget/            WidgetKit 桌面小组件
├── LegadoEngine/                  本地 Swift Package：柴阅引擎/阅读器移植与宿主门面
├── Config/                        Info.plist、QiReaderLite.entitlements
├── scripts/build-ipa.sh           本地免签 IPA 构建脚本
├── test/                          Node 门禁、Swift 原生层测试、结构与 Linux 编译检查
├── docs/                          书源制作/适配手册、引擎移植、架构设计与交付说明
├── sources/                       适配与回归用书源 JSON（不打包进 App）
├── tools/                         辅助工具脚本
├── preview/                       预览页面
├── ios-certificate/               签名证书与描述文件说明
├── .github/workflows/build-ipa.yml GitHub Actions 出 IPA 流程
├── codemagic.yaml                 Codemagic 云端构建配置
├── package.json                   Node 门禁依赖与脚本
└── QiReaderLite.xcodeproj         Xcode 工程
```

## 环境要求

- 运行 App：iOS 26.0 及以上。
- 本地构建：macOS + Xcode 26 及以上（需要 iOS 26 SDK）；工程部署目标为 iOS 26.0。
- Node 门禁：安装 Node.js 与 npm，并执行 `npm install` 安装 `package.json` 中的开发依赖。
- 完整引擎测试：需要 macOS/Xcode 提供的 JavaScriptCore；Linux 环境只能覆盖部分 Core/引擎编译与静态、契约门禁。

## 构建与打包

### 本地构建

```bash
./scripts/build-ipa.sh
```

脚本只能在 macOS 上运行，使用 Release 配置生成未签名 IPA，产物为 `build/QingYue-YYYYMMDD.ipa`。

### GitHub Actions（出 IPA）

工作流 `.github/workflows/build-ipa.yml`（名称「出 IPA」）在推送到 `main` 或手动触发 `workflow_dispatch` 时运行；同一 ref 的新任务会取消旧任务。Runner 为 `macos-26`，固定使用 `Xcode_26.2`，构建流程包括：

1. 在 `LegadoEngine` 中运行权威测试 `swift test`，并依次运行 `ChaiyueProbe` 至 `ChaiyueProbe5` 探针（覆盖登录表单、登录面板、书山聚合全链、token 管道、发现页筛选 action 等；部分探针会访问真实站点）。
2. 解析 Swift Package 依赖后，生成 `QiReaderLite/Core/EngineRevision.generated.swift`，写入当前 `HEAD` 的完整 40 位 SHA。
3. 通过 `CURRENT_PROJECT_VERSION=${{ github.run_number }}` 覆写 build 号，执行 Release 免签编译。
4. 打包 `QingYue.ipa`（带通配符占位 `embedded.mobileprovision`）和 `QingYue-noprov.ipa`（不含描述文件，供自签工具使用）。
5. 上传 Artifacts：`QingYue-ipa`（`build/ipa/*.ipa`，保留 7 天）和 `build-log`（`b.log`）。
6. 将两个 IPA 推送到独立分支 `ipa-build` 的 `out/QingYue.ipa` 与 `out/QingYue-noprov.ipa`，不会修改 `main`。

下载地址：

- `https://github.com/806927125/qireaderlite/blob/ipa-build/out/QingYue.ipa`
- `https://github.com/806927125/qireaderlite/blob/ipa-build/out/QingYue-noprov.ipa`

### Codemagic

`codemagic.yaml` 提供两个 workflow：

- `build_signed_ipa`：已签名 IPA，需要配置 Apple 证书与描述文件，说明见 `ios-certificate/README.md`，产物为 `build/QingYue-signed-YYYYMMDD.ipa`。
- `build_unsigned_ipa`：免签 IPA，产物为 `build/ipa/QingYue.ipa`。

两个 workflow 均使用 `mac_mini_m2` 与 Xcode 26.6，Artifacts 路径为 `build/*.ipa`。yaml 中显式指定的版本号与 GitHub Actions 通过 `run_number` 注入的 build 号相互独立。

### 安装说明

免签 IPA 需要使用自签工具安装；使用免费 Apple ID 签名通常需要每 7 天重签一次。修改 `PRODUCT_BUNDLE_IDENTIFIER` 后重新签名，可以与手机上已有的其他包共存。

## 测试与门禁

安装依赖后运行全部 Node 门禁与 Swift 原生层测试：

```bash
npm install
npm test
# 等价于
bash test/run-all-gates.sh
```

`test/run-all-gates.sh` 注册了 100 余项 Node 门禁，覆盖宿主与引擎契约、Chaiyue 移植契约、登录/书源/状态/Cookie/导入导出、阅读器/漫画/进度/设置/主题/玻璃/动效、文件选择、workflow YAML、Linux 编译门禁等；其中包含变异对照脚本（`test/mutation-*.sh`，会临时修改源码，相关目录存在未提交改动时会跳过）。脚本末尾执行 `test/run-swift-tests.sh`，对 Core/引擎做 Swift 原生层真编真跑；环境中没有 `swiftc` 时跳过。旧版门禁已归档至 `test/retired/`。

常用单项检查：

```bash
bash test/syntax-parse-gate.sh      # 使用 swiftc -parse 扫描 App 全部 Swift 源码
bash test/linux-compile-gate.sh     # Linux 下用 swiftc 检查 Core 并链接引擎
python3 test/swift-structure.py     # Swift 结构校验
```

引擎权威测试与探针（完整运行需要 macOS，部分探针需要网络访问真实站点）：

```bash
cd LegadoEngine
swift test
swift run ChaiyueProbe
swift run ChaiyueProbe2
swift run ChaiyueProbe3
swift run ChaiyueProbe4
swift run ChaiyueProbe5
```

说明：Linux 环境没有 JavaScriptCore，涉及 JS 求值的完整测试需要在 macOS/CI 上运行；Linux 只能验证 Foundation/Core 层和静态、契约类门禁。

## 开发与贡献

- 宿主 App 位于 `QiReaderLite/`，通过本地包门面 `LegadoEngine` 调用引擎；`LegadoEngine/Sources/Chaiyue*` 是柴阅源码的移植层。宿主侧引用引擎类型时使用 `LegadoEngineHost.*` 别名，避免与宿主自己的 `Book`、`Chapter`、`BookSource` 类型重名。
- `QiReaderLite/Core/EngineRevision.generated.swift` 由 CI 在编译前覆写为当前 commit 的完整 SHA，仓库中的 `unknown` 只是占位，不要手改。
- 调整书源规则适配时，可参考 `docs/` 下的书源制作与适配手册，并在 `sources/` 中放置测试书源；`sources/` 不会作为 App 资源打包。
- 修改引擎或阅读器后，请同步检查 `LegadoEngine` 的测试与探针；提交前运行 `bash test/run-all-gates.sh` 及与改动相关的门禁。

## 已知限制与注意事项

- App 最低要求 iOS 26.0；完整编译、SwiftUI/UIKit/WebKit/JavaScriptCore 相关测试需要 macOS 与 Xcode 26，Linux 环境无法覆盖 iOS 界面层与 JS 运行时测试。
- 书源的实际可用性取决于站点结构变化与书源规则本身；仓库提供适配手册和测试书源，但不保证所有外部书源长期可用。
- 宿主侧书源 `eventListener` 回调（`ChaiyueReaderHost.callBack`）目前仅记录日志，未实现业务回调。
- WebDAV 恢复完成后需要重启 App 才能完全生效。
- 小组件依赖 App Group 中的快照文件；如果重签后的包未保留 App Group 权限，或尚未打开过 App 生成快照，小组件显示引导占位。
- 后台追更由系统 `BGAppRefreshTask` 调度，不是精确定时任务；本地通知需要用户授权。
- 在线朗读源默认为空，需要在「朗读设置」中新增或导入 JSON 后才能使用；否则使用系统语音或本地神经语音。
- 宿主能力声明、诊断粒度和跨宿主验证的已知缺口记录在 `docs/书源支持层设计.md`。
- 仓库根目录当前没有 `LICENSE` 文件。`LegadoEngine/Sources/Chaiyue*` 是 GPL-3.0 的柴阅（Chaiyue）源码；自用且不分发不触发 GPL 分发义务，向外分发二进制或上架需整体以 GPL-3.0 发布并提供对应源码。宿主门面 `Sources/LegadoEngine` 与宿主 App 为项目自写代码。详见 `LegadoEngine/README.md` 与 `docs/移植-柴阅引擎.md`。

## 参考文档

- [LegadoEngine/README.md](LegadoEngine/README.md)
- [docs/轻阅Lite-书源制作手册.md](docs/轻阅Lite-书源制作手册.md)
- [docs/书源适配手册-规则.md](docs/书源适配手册-规则.md)
- [docs/书源支持层设计.md](docs/书源支持层设计.md)
- [docs/移植-柴阅引擎.md](docs/移植-柴阅引擎.md)
- [docs/柴阅阅读器-宿主接线.md](docs/柴阅阅读器-宿主接线.md)
- [docs/柴阅阅读器移植-分工与地图.md](docs/柴阅阅读器移植-分工与地图.md)
- [docs/引擎替换-阅读2.0架构结论.md](docs/引擎替换-阅读2.0架构结论.md)
- [ios-certificate/README.md](ios-certificate/README.md)
- [test/retired/README.md](test/retired/README.md)
