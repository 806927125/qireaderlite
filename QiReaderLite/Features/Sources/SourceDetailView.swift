import SwiftUI
import UIKit
import LegadoEngine

// ⭐⭐⭐⭐⭐ **书源详情面板（轻阅宿主侧）**（2026-12-01 · 用户「你看看柴阅和你的差别」）⭐⭐⭐⭐⭐
//
// ⚠️⚠️⚠️ **柴阅的层级是这样的** ⭐⭐⭐⭐⭐
//   ```
//   书源列表 ──点源行──▶ 【书源详情面板】  ← 柴阅的 SourceSheet
//                        ├─ 搜索（开关）      ← Legado 的 enabled
//                        ├─ 发现（开关）      ← Legado 的 enabledExplore
//                        ├─ 分组
//                        ├─ 登录
//                        └─ 校验
//                        └─ 编辑 / 分享 / 删除
//   ```
//   ⇒ 轻阅以前点源行 = **直接切换启用/停用** ⇒ **永远进不去「这个源怎么配」** ⭐⭐⭐
//   ⇒ 「变量设置 / 登录与设置」是**书源级**的事 ⇒ 归到这一层（**不是**登录表单里）⭐⭐⭐
//
// ⭐⭐⭐⭐⭐ **UI 本体在柴阅包里**（`ChaiyueSourceDetailPanel`）⭐⭐⭐⭐⭐
//   ⇒ 宿主只 `import LegadoEngine` ⇒ 走门面转发（不撞柴阅的模型名）⭐⭐⭐
struct SourceDetailView: View {
    /// 书源地址（按地址取 ⇒ 面板开着时开关能立刻生效）
    let sourceURL: String

    @EnvironmentObject private var store: SourceStore
    @Environment(\.dismiss) private var dismiss

    /// 分组
    @State private var showGroup = false
    @State private var groupName = ""
    /// 变量设置
    @State private var showVars = false
    /// 登录与设置
    @State private var showLogin = false
    /// 校验
    @State private var checking = false
    @State private var checkNote: String? = nil
    /// 分享
    @State private var shareURL: URL? = nil
    /// ⭐⭐⭐ 二维码分享（2026-12-16 用户拍板 · 批4）
    @State private var showQR = false
    /// ⭐ JS 沙盒权限（build 1044 · P3-8）
    @State private var showJSSandbox = false
    @AppStorage(LabsFlags.key("jsSandbox")) private var labsJSSandbox = LabsFlags.defaultOn("jsSandbox")
    /// 删除
    @State private var showDelete = false

    // MARK: - 数据

    private var source: BookSource? { store.source(id: sourceURL) }

    private var displayName: String {
        let n = source?.bookSourceName ?? ""
        return n.isEmpty ? "(未命名)" : n
    }

    /// ⭐⭐⭐ 有没有发现规则（没有 ⇒ 不显示「发现」行；柴阅同款判据）⭐⭐⭐
    private var hasExplore: Bool {
        guard let s = source else { return false }
        // ⚠️ 判据：**列表规则**或**顶层 exploreUrl** 任一非空 ⇒ 这个源有发现页 ⭐⭐⭐
        if !s.ruleExplore.bookList.isEmpty { return true }
        if !s.ruleExplore.exploreUrl.isEmpty { return true }
        if let u = s.exploreUrl, !u.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        return false
    }

    /// ⭐⭐⭐ 有没有登录界面（没有 ⇒ 不显示「登录与设置」行）⭐⭐⭐
    ///   ⇒ **判据抽成 Core 的纯函数**（`SourceLoginOptions.hasLogin`）⇒ 与发现页分类胶囊的人头图标
    ///     **同一份真相** ⇒ 两边不会漂 ⭐⭐⭐
    private var hasLogin: Bool {
        guard let s = source else { return false }
        return SourceLoginOptions.hasLogin(loginUi: s.loginUi, loginUrl: s.loginUrl)
    }

    /// ⭐⭐⭐ 分组文字（柴阅详情面板那一行右侧显示的东西）⭐⭐⭐
    ///
    /// ⚠️⭐⭐⭐ **不能用 `source.groups`**（2026-12-01 CI 实锤）⭐⭐⭐
    ///   ⇒ `groups` 是**柴阅模型**（`ChaiyueModels.BookSource`）上的计算属性 ⭐⭐⭐
    ///   ⇒ 而宿主用的是**自己的** `BookSource`（`QiReaderLite/Core/BookSource.swift`）
    ///     ⇒ 那边只有 `bookSourceGroup`（**一个字符串**，多个分组用逗号分隔）⭐⭐⭐
    ///   ⇒ CI 报「value of type 'BookSource' has no member 'groups'」⭐⭐⭐
    ///   ⇒ 正解：用宿主自己的 **`groupPath`**（按逗号拆成数组）⇒ 用「、」连接（与柴阅一致）⭐⭐⭐
    ///     （空 ⇒ 柴阅面板自己显示「无」）⭐⭐⭐
    private var groupText: String {
        source?.groupPath.joined(separator: "、") ?? ""
    }

    /// ⭐⭐⭐ **宿主扩展行**（插在「分组」与「校验」之间 —— 柴阅同款层级）⭐⭐⭐
    private var extraRows: [ChaiyueSourceDetailRow] {
        var rows: [ChaiyueSourceDetailRow] = [
            // 变量设置（站方变量 / 线路 / 番茄兜底）—— **书源级** ⇒ 不塞进登录表单
            ChaiyueSourceDetailRow(icon: "slider.horizontal.3", title: "变量设置") {
                showVars = true
            },
            // ⭐⭐⭐ 二维码分享（2026-12-16 · 批4）：另一台手机扫码即导入 ⭐⭐⭐
            ChaiyueSourceDetailRow(icon: "qrcode", title: "二维码") {
                showQR = true
            }
        ]
        // ⭐ JS 沙盒权限（build 1044 · P3-8）：按来源管 JS 能干什么（实验室开关关掉就藏）
        if labsJSSandbox {
            rows.append(ChaiyueSourceDetailRow(icon: "lock.shield", title: "JS 沙盒权限") {
                showJSSandbox = true
            })
        }
        if hasLogin {
            rows.append(
                // ⚠️⭐⭐⭐ **标题照搬柴阅：就叫「登录」**（2026-12-01 用户截图实证）⭐⭐⭐
                //   ⇒ 用户原话：「登录应该先进的是图二这种，然后点登录再试书源登录」⭐⭐⭐
                //   ⇒ 柴阅那行就叫「登录」⇒ 轻阅叫「登录与设置」⇒ 措辞就不像柴阅 ⭐⭐⭐
                ChaiyueSourceDetailRow(icon: "key", title: "登录") {
                    showLogin = true
                })
        }
        return rows
    }

    // MARK: - 视图

    var body: some View {
        Group {
            if let s = source {
                ChaiyueSourceDetailPanelBridge(
                    name: displayName,
                    url: s.bookSourceUrl,
                    enabled: s.enabled,
                    enabledExplore: s.enabledExplore,
                    hasExplore: hasExplore,
                    // ⚠️ 「登录」行**交给宿主扩展行**（「登录与设置」）⇒ 柴阅那一行不重复出现
                    hasLogin: false,
                    groupText: groupText,
                    checkNote: checkNote,
                    checkBusy: checking,
                    comment: s.bookSourceComment,
                    extraRows: extraRows,
                    onToggleSearch: { on in
                        store.setEnabled(on, for: sourceURL)
                    },
                    onToggleExplore: { on in
                        store.setExploreEnabled(on, for: sourceURL)
                    },
                    onGroup: {
                        groupName = source?.bookSourceGroup ?? ""
                        showGroup = true
                    },
                    onCheck: { runCheck() },
                    onShare: { share() },
                    onDelete: { showDelete = true })
            } else {
                // 源被删了 ⇒ 关掉自己（柴阅同款：找不到源就 dismiss）
                Color.clear.onAppear { dismiss() }
            }
        }
        // ⚠️⚠️⚠️ **不再强制浅色**（2026-12-01 用户截图实证）⭐⭐⭐⭐⭐
        //   ⇒ 柴阅/栖阅的玻璃是**动态色** ⇒ 深色 App 下就是深色玻璃 ⭐⭐⭐
        //   ⇒ 轻阅以前强制浅色 ⇒ 浅色玻璃压深色底 ⇒ 不通透 ⇒ 「不像一块大玻璃」⭐⭐⭐
        //   ⇒ 现在**跟随 App 主题** ⇒ 与柴阅的深色模式一致 ⭐⭐⭐
        // ⭐⭐⭐⭐⭐ **柴阅的呈现方式：半屏 / 大卡 + 顶部拖拽条**（2026-12-01 用户截图实证）⭐⭐⭐⭐⭐
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        // ⭐⭐⭐⭐⭐⭐ **外面这一层也要是玻璃**（2026-12-01 用户截图实证）⭐⭐⭐⭐⭐⭐
        //   ⇒ 用户原话：「现在是玻璃了，但是**外面这一层没有**」⭐⭐⭐
        //   ⇒ ① sheet 背景透明（玻璃才采得到下面的书源列表页）
        //     ② 面板整体套**宿主自己的系统玻璃**（`liquidGlass` = iOS 26 的 `.glassEffect`）⭐⭐⭐
        .presentationBackground(.clear)
        // ⭐⭐⭐⭐⭐ **玻璃要【贴合内容高度】**，不要铺满（2026-12-01 用户截图实证）⭐⭐⭐⭐⭐
        //   ⇒ 铺满 ⇒ 内容少时（没有「发现」「登录」行的源）⇒ **面板下半截是一块空玻璃**
        //     ⇒ 用户：「下面显示的有 bug」⭐⭐⭐
        //   ⇒ 柴阅那边玻璃是**贴内容**的（内容多 ⇒ 看着是满的）⇒ 两边观感一致 ⭐⭐⭐⭐⭐
        //   ⇒ 宽度仍铺满（横条排版需要）⭐⭐⭐
        .frame(maxWidth: .infinity)
        // ⭐⭐⭐⭐⭐⭐ **玻璃底边要【跟面板底对齐】，别停在安全区上沿**（2026-12-02 用户截图实证）⭐⭐⭐⭐⭐⭐
        //   ⇒ 症状：NovelHub 详情面板的**玻璃底边（那条高光）横切在「分享」行中间**，
        //     下面还漏出【底部安全区】那条深色带 ⇒ 用户：「ui 下面那个显示 bug」⭐⭐⭐
        //   ⇒ 根因（像素实测）：玻璃底边停在屏幕 **95.68%**（= 底部安全区上沿），
        //     而**柴阅那边的玻璃是一路铺到屏幕底**的（实测无此横线）⇒ 差的就是这 34pt ⭐⭐⭐⭐⭐
        //   ⇒ ⚠️ **build351 的教训：光给内容加 `.ignoresSafeArea` 没用**（实测亮线位置一模一样）
        //     ⇒ 它只改【布局】，玻璃形状仍按被修饰视图的 frame 画 ⇒ 底边原地不动 ⭐⭐⭐⭐⭐
        //   ⇒ 正解：**玻璃形状自己**改成「底角 0 + 往下延伸」⇒ `bleedBottom: true` ⭐⭐⭐⭐⭐
        //   ⚠️ **不钉死档位**（柴阅上游是 `qSheet([.medium, .large])`，**没有 selection**）⭐⭐⭐
        .liquidGlass(cornerRadius: 38, variant: .clear, minVeil: 0, bleedBottom: true)
        // ── 变量设置 ─────────────────────────────────────────────
        .sheet(isPresented: $showVars) {
            if let s = source {
                SourceVariablesSheet(source: s)
            }
        }
        // ── 登录与设置 ───────────────────────────────────────────
        .sheet(isPresented: $showLogin) {
            if let s = source {
                SourceLoginSheet(source: s)
            }
        }
        // ── 分组 ─────────────────────────────────────────────────
        .alert("分组", isPresented: $showGroup) {
            TextField("分组名（多个用逗号分隔）", text: $groupName)
            Button("取消", role: .cancel) {}
            Button("确定") {
                store.setGroup(groupName.trimmingCharacters(in: .whitespaces), for: sourceURL)
            }
        }
        // ── 删除 ─────────────────────────────────────────────────
        .confirmationDialog("删除「\(displayName)」？",
                            isPresented: $showDelete,
                            titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                store.remove(ids: [sourceURL])
                dismiss()
            }
            Button("取消", role: .cancel) {}
        }
        // ── 分享 ─────────────────────────────────────────────────
        .sheet(isPresented: Binding(
            get: { shareURL != nil },
            set: { if !$0 { shareURL = nil } })) {
            if let u = shareURL {
                ShareSheet(items: [u])
            }
        }
        // ── ⭐⭐⭐ 二维码分享（2026-12-16 · 批4）────────────────────
        .sheet(isPresented: $showQR) {
            if let s = source {
                SourceQRCodeSheet(source: s)
            }
        }
        // ── JS 沙盒权限（build 1044 · P3-8）
        .sheet(isPresented: $showJSSandbox) {
            JSSandboxSheet(ownerId: sourceURL, title: source?.name ?? "")
        }
    }

    // MARK: - 动作

    /// ⭐⭐⭐ **校验**（跑一遍完整链路：发现 → 详情 → 目录 → 正文）⭐⭐⭐
    ///
    /// ⚠️ 用的是轻阅自己的 `SourceTestRunner`（纯 Foundation ⇒ 真跑得出结论）⭐⭐⭐
    ///   ⇒ 结论写回那一行的右侧（柴阅同款：右侧显示 ms / 失效）⭐⭐⭐
    private func runCheck() {
        guard let s = source, !checking else { return }
        checking = true
        checkNote = nil
        Task { @MainActor in
            let r = await SourceTestRunner.run(s)
            let total = r.stages.reduce(0) { $0 + $1.ms }
            if r.failed == 0 {
                checkNote = "通过 \(r.passed)/\(r.stages.count) · \(String(format: "%.1f", Double(total) / 1000))s"
            } else {
                checkNote = "失败 \(r.failed)/\(r.stages.count) 步"
            }
            checking = false
        }
    }

    /// ⭐⭐⭐ **分享这个源**（导出成 JSON 文件交给系统分享面板）⭐⭐⭐
    private func share() {
        guard let s = source else { return }
        // ⚠️ 优先用**导入时留的原始 JSON**（字段全 ⇒ 对方导入不丢东西）⭐⭐⭐
        let data: Data
        if let raw = SourceRawArchive.raw(for: s.bookSourceUrl),
           let d = try? JSONSerialization.data(withJSONObject: raw,
                                              options: [.prettyPrinted, .sortedKeys]) {
            data = d
        } else if let d = try? AppEncoder.encode([s]) {
            data = d
        } else {
            Toast.show("导出失败：这个源序列化不出来")
            return
        }
        let name = (s.bookSourceName.isEmpty ? "bookSource" : s.bookSourceName) + ".json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try data.write(to: url, options: .atomic)
            shareURL = url
        } catch {
            Toast.show("导出失败：\(error.localizedDescription)")
        }
    }
}

// ⭐⭐⭐⭐⭐ **系统分享面板**（`UIActivityViewController` 的 SwiftUI 壳）⭐⭐⭐⭐⭐
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
