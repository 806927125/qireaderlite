import SwiftUI

// ⭐⭐⭐ 定时巡检（build 1044 · 2026-12-27「全做」清单 P3 第 9 项）⭐⭐⭐
//
// 一句话：隔一段时间自动把「书源体检」（SourceHealthStore.checkAll）跑一轮
//   ⇒ 后台任务看板留一条 + 通知中心发一条（新增失效 N 个 / 恢复 M 个）
//
// 纯逻辑（开关 / 间隔 / 该不该跑 / 文案）在 Core/SourcePatrol.swift（沙盒门禁真跑）
// 这里：落地的中心 + 界面

@MainActor
final class SourcePatrolCenter: ObservableObject {
    static let shared = SourcePatrolCenter()

    @Published private(set) var running = false
    @Published private(set) var summary: String = SourcePatrol.lastSummary()
    @Published private(set) var lastRun: Date? = SourcePatrol.lastRun()

    /// 到点了就跑（进书源页 / 设置页时调）
    func runIfDue(_ store: SourceStore) {
        guard SourcePatrol.due() else { return }
        run(store)
    }

    /// 真跑一轮：走 SourceHealthStore.checkAll（与「书源健康看板」同一套检测口径）
    func run(_ store: SourceStore) {
        guard !running else { return }
        let health = SourceHealthStore.shared
        guard !health.checking else { return }
        let targets = store.enabled
        guard !targets.isEmpty else { return }
        running = true

        // 巡检前已经失效的（算「新增」用）
        let before = Set(targets.map(\.bookSourceUrl).filter { health.isDead($0) })
        let taskID = BackgroundTaskCenter.shared.enqueue(kind: .update, title: "书源巡检",
                                                          detail: "定时巡检", total: targets.count)
        BackgroundTaskCenter.shared.start(taskID)
        health.checkAll(store, force: true)

        Task { @MainActor [weak self] in
            guard let self else { return }
            // 等 checkAll 跑完（它收尾时把 checking 置回 false）；最多等 ~30 分钟
            var ticks = 0
            while health.checking && ticks < 6000 {
                try? await Task.sleep(nanoseconds: 300_000_000)
                BackgroundTaskCenter.shared.progress(taskID, done: health.doneCount)
                ticks += 1
            }
            let after = Set(targets.map(\.bookSourceUrl).filter { health.isDead($0) })
            let newDead = after.subtracting(before)
            let recovered = before.subtracting(after)
            let text = SourcePatrol.summary(total: targets.count, ok: max(0, targets.count - after.count),
                                            dead: after.count, newDead: newDead.count)
            var detail = text
            if !recovered.isEmpty { detail += " · 恢复 \(recovered.count) 个" }
            let now = Date()
            SourcePatrol.setLastRun(now)
            SourcePatrol.setLastSummary(text)
            self.summary = text
            self.lastRun = now
            self.running = false
            BackgroundTaskCenter.shared.finish(taskID, ok: true, message: text)
            NoticeCenter.shared.post(kind: .sourceFailed, title: "书源巡检", detail: detail)
        }
    }
}

struct SourcePatrolScreen: View {
    @EnvironmentObject private var store: SourceStore
    @AppStorage(SourcePatrol.enabledKey) private var patrolOn = false
    @AppStorage(SourcePatrol.intervalKey) private var intervalHours = SourcePatrol.defaultIntervalHours
    @ObservedObject private var center = SourcePatrolCenter.shared
    @ObservedObject private var health = SourceHealthStore.shared

    private var lastRunText: String {
        guard let d = center.lastRun else { return "还没跑过" }
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f.string(from: d)
    }

    var body: some View {
        SettingsScreenScaffold(title: "定时巡检", subtitle: "隔一段时间自动把书源体检跑一轮，结果进通知中心") {
            VStack(spacing: 0) {
                SettingsToggleRow(icon: "stethoscope",
                                  title: "自动巡检",
                                  subtitle: "到点自动跑「书源健康看板」那一套检测（发现页分类优先，回落搜索；滑动窗口 3 并发）",
                                  isOn: $patrolOn, tint: Theme.tagGreen)
                divider
                HStack(spacing: 10) {
                    Image(systemName: "clock")
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.tagBlue)
                        .frame(width: 26)
                    Text("间隔")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.ink)
                    Spacer(minLength: 6)
                    Picker("", selection: $intervalHours) {
                        ForEach(SourcePatrol.intervalChoices, id: \.self) { h in
                            Text("\(h) 小时").tag(h)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                }
                .padding(.vertical, 10)
                .opacity(patrolOn ? 1 : 0.5)
                divider
                HStack(spacing: 10) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.tagPurple)
                        .frame(width: 26)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("下次巡检").font(.system(size: 14)).foregroundStyle(Theme.ink)
                        Text(patrolOn ? SourcePatrol.nextRunText() : "自动巡检没开")
                            .font(.system(size: 11)).foregroundStyle(Theme.sub)
                    }
                    Spacer(minLength: 6)
                }
                .padding(.vertical, 10)
                divider
                HStack(spacing: 10) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.tagOrange)
                        .frame(width: 26)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("上次巡检").font(.system(size: 14)).foregroundStyle(Theme.ink)
                        Text(lastRunText + (center.summary.isEmpty ? "" : " · " + center.summary))
                            .font(.system(size: 11)).foregroundStyle(Theme.sub)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 6)
                }
                .padding(.vertical, 10)
            }
            .padding(.horizontal, 14)
            .glassCard(cornerRadius: 16, strong: true)

            VStack(alignment: .leading, spacing: 10) {
                Button {
                    SourcePatrolCenter.shared.run(store)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "play.circle").font(.system(size: 15)).foregroundStyle(Theme.accent)
                        Text(center.running || health.checking ? "巡检中…" : "现在巡检一轮")
                            .font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.accent)
                        Spacer(minLength: 6)
                    }
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(center.running || health.checking || store.enabled.isEmpty)
                if health.checking {
                    ProgressView(value: health.totalCount > 0 ? Double(health.doneCount) / Double(health.totalCount) : 0)
                        .tint(Theme.accent)
                    Text("已查 \(health.doneCount) / \(health.totalCount) 个源")
                        .font(.system(size: 11)).foregroundStyle(Theme.sub)
                }
            }
            .padding(.horizontal, 14)
            .glassCard(cornerRadius: 16, strong: true)

            Text("说明：巡检会真发请求（每个源一次发现分类或搜索），所以默认关，由你自己打开。巡检结果会进通知中心（书源巡检）和后台任务看板。")
                .font(.system(size: 11))
                .foregroundStyle(Theme.sub)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var divider: some View {
        Rectangle().fill(Theme.line).frame(height: 1)
    }
}
