import SwiftUI

// ⭐⭐⭐⭐⭐ **书源健康看板**（2026-12-17 用户拍板：「书源健康看板」）⭐⭐⭐⭐⭐
//
//   · 绿 = 最近检测成功；黄 = 没测过；红 = 连续失败 ≥3 次（失效）⭐⭐⭐
//   · 「立即检测」全量跑一轮（3 并发滑动窗口，与全源搜索同一条防线）⭐⭐⭐
//   · 「搜索跳过失效源」默认开：全源搜索不再浪费时间试死源 ⭐⭐⭐
//   · 「连续失败自动禁用」默认关：禁用是用户的决定；失效行也带手动「停用」按钮 ⭐⭐⭐
//   · 与「书源测速」互补：测速管「哪个源快」（一次性），看板管「哪个源还活着」（持续档案）⭐⭐⭐
struct SourceHealthView: View {
    @EnvironmentObject private var store: SourceStore
    @ObservedObject private var health = SourceHealthStore.shared
    @Environment(\.dismiss) private var dismiss

    private var sources: [BookSource] { store.enabled }

    /// ⭐⭐⭐⭐⭐ **build 1090（用户：「健康看板检测的时候 app 很卡」）：行顺序缓存在 @State**
    ///   以前 `ordered` 是计算属性 ⇒ 检测中每 ~0.5s 的 revision / 每 16 条的 doneCount 都会：
    ///     ① 把 1,355 个 BookSource **重新排序**（~14k 次 rank 比较 + 3 万次字典查）
    ///     ② 再把整份 ordered 包成 enumerated 数组 ⇒ 1,355 个 BookSource（上百个 String 字段）**整份拷一遍**
    ///   ⇒ 主线程每批刷新都被这几毫秒到几十毫秒占满 ⇒ 滚动/点「停止」都卡 ⭐⭐⭐
    ///   ⇒ 现在：只在「进页 / 源数量变了 / 检测开始↔结束」时重排；检测中顺序稳定，
    ///     行内容（状态色 / 延迟）照旧跟着 `revision` 刷新（是 row 自己读 records）⭐⭐⭐
    @State private var displayed: [BookSource] = []

    /// 排序：失效的排最前（要处理）→ 没测过的 → 健康的按延迟升序（排序键仍是 View 方法 rank，build899 教训）
    private func reorder() {
        displayed = sources.sorted { rank($0) < rank($1) }
    }

    /// ⚠️ 排序键必须是**方法**不能是排序闭包里的嵌套 func：
    ///   嵌套 func 不继承 View 的 MainActor 隔离 ⇒ 读 health.records 编译报错（build899 教训）
    private func rank(_ s: BookSource) -> (Int, Int) {
        let r = health.records[s.bookSourceUrl]
        if health.isDead(s.bookSourceUrl) { return (0, -(r?.failStreak ?? 0)) }
        guard let r else { return (1, 0) }
        return (2, r.latencyMs ?? 999_999)
    }

    /// ⭐ build 1090：不建中间数组（以前 `sources.filter{…}.count` 每次 body 求值都拷一遍源结构体）
    private var deadCount: Int {
        displayed.reduce(into: 0) { n, s in if health.isDead(s.bookSourceUrl) { n += 1 } }
    }

    /// 启用源数量：首帧 `displayed` 还没填时退回 `store.enabled.count`（避免闪「0 个启用源」）
    private var enabledCount: Int { displayed.isEmpty ? store.enabled.count : displayed.count }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    summaryRow
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    togglesRow
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                // ⭐ build 1090：**按下标遍历**（displayed 缓存在 @State）——
                //   不再每次刷新都 sort + 把整份数组包成 enumerated 整份拷 1,355 个 BookSource
                ForEach(displayed.indices, id: \.self) { i in
                    row(displayed[i])
                        .cardAppear(i)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 5, leading: 12, bottom: 5, trailing: 12))
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(PageBackdrop())
            .navigationTitle("书源健康看板")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            // ⭐ build 1090：只在这三个时机重排（检测中不再每批结果都重排/重排）
            .onAppear { reorder() }
            .onChange(of: store.sources.count) { _, _ in reorder() }
            .onChange(of: health.checking) { _, _ in reorder() }
        }
    }

    private var summaryRow: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(health.checking
                     ? "检测中 \(health.doneCount)/\(health.totalCount)"
                     : "\(enabledCount) 个启用源 · \(deadCount) 个失效")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.ink)
                Text("绿=正常 · 黄=没测过 · 红=连败≥\(SourceHealthStore.deadStreak)次")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.sub)
            }
            Spacer(minLength: 8)
            Button {
                if health.checking {
                    health.stop()
                } else {
                    health.checkAll(store, force: true)
                }
            } label: {
                Text(health.checking ? "停止" : "立即检测")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .frame(height: 36)
                    .background(health.checking ? Color.red.opacity(0.75) : Theme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(sources.isEmpty)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .glassCard(cornerRadius: 16)
    }

    private var togglesRow: some View {
        VStack(spacing: 0) {
            SettingsToggleRow(icon: "magnifyingglass", title: "搜索跳过失效源",
                              subtitle: "全源搜索不再浪费时间试连败≥\(SourceHealthStore.deadStreak)次的源",
                              isOn: $health.skipDead, tint: Theme.tagBlue)
            Rectangle().fill(Theme.ink.opacity(0.07)).frame(height: 1).padding(.leading, 36)
            SettingsToggleRow(icon: "powersleep", title: "连续失败自动禁用",
                              subtitle: "连败≥\(SourceHealthStore.deadStreak)次直接停用（默认关，也可在下方手动停用）",
                              isOn: $health.autoDisable, tint: Theme.tagBlue)
        }
        .padding(.horizontal, 12)
        .glassCard(cornerRadius: 16)
    }

    private func row(_ s: BookSource) -> some View {
        let r = health.records[s.bookSourceUrl]
        let dead = health.isDead(s.bookSourceUrl)
        return HStack(spacing: 11) {
            Circle()
                .fill(dead ? Color.red : (r == nil ? Color.yellow : Color.green))
                .frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 3) {
                Text(s.bookSourceName.isEmpty ? "(未命名)" : s.bookSourceName)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Text(subtitle(r, dead: dead))
                    .font(.system(size: 11))
                    .foregroundStyle(dead ? Color.red.opacity(0.85) : Theme.sub.opacity(0.75))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if dead {
                Button {
                    store.setEnabled(false, for: s.bookSourceUrl)
                } label: {
                    Text("停用")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.red)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.red.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
            } else if let ms = r?.latencyMs {
                Text(ms < 1000 ? "\(ms)ms" : String(format: "%.2fs", Double(ms) / 1000))
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(ms < 1500 ? .green : (ms < 4000 ? .orange : .red))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background((ms < 1500 ? Color.green : (ms < 4000 ? Color.orange : Color.red)).opacity(0.14), in: Capsule())
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .glassCard(cornerRadius: 16)
    }

    private func subtitle(_ r: SourceHealthRecord?, dead: Bool) -> String {
        guard let r else { return "还没测过（搜索/检测后自动记录）" }
        let when = Self.clock.string(from: r.checkedAt)
        if dead { return "连败 \(r.failStreak) 次 · 最近 \(when)" }
        return r.ok ? "正常 · 最近 \(when)" : "失败 \(r.failStreak) 次 · 最近 \(when)"
    }

    private static let clock: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()
}