import SwiftUI

/// **跨域观测时间线**（2026-12-21 · ③ 观测引擎）
///
/// ⭐⭐⭐⭐⭐ **为什么需要**：帧率 / 动画 / 引擎 / 网络 / 图片 原来各记各的
///   ⇒ 一次卡顿要人工把五个来源的时间对齐才能归因 ⭐⭐⭐
/// ⇒ 现在**一条时间线**：五域按时间排在一起 ⇒ 一屏看出「掉帧那一刻，动画降没降档、引擎慢在哪」⭐⭐⭐
///
/// ⚠️ 发布构建只记**各域计数**（明细环是 DEBUG）⇒ 这个页面在 release 里看不到明细（省电/省内存）⭐⭐⭐
struct ObsTimelineView: View {
    @State private var tick = 0
    @State private var filter: String = "all"

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var events: [ObsEvent] {
        _ = tick
        let all = ObsBus.shared.snapshot()
        if filter == "all" { return all }
        return all.filter { $0.domain.rawValue == filter }
    }

    private var counts: [ObsDomain: Int] {
        _ = tick
        return ObsBus.shared.counts()
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        ForEach(["all"] + ObsDomain.allCases.map { $0.rawValue }, id: \.self) { f in
                            Button { filter = f } label: {
                                Text(f == "all" ? "全部" : f)
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(filter == f ? Theme.accent.opacity(0.25) : Color.clear,
                                                in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    HStack(spacing: 10) {
                        ForEach(ObsDomain.allCases, id: \.self) { d in
                            Text(d.rawValue + " " + String(counts[d] ?? 0))
                                .font(.caption2.monospaced())
                                .foregroundStyle(Theme.sub)
                        }
                    }
                }
            }
            Section {
                if events.isEmpty {
                    Text("还没有事件（先动一动：滑列表 / 进书源 / 打开漫画）")
                        .font(.caption)
                        .foregroundStyle(Theme.sub)
                } else {
                    ForEach(Array(events.reversed().enumerated()), id: \.offset) { _, e in
                        Text(e.line)
                            .font(.caption.monospaced())
                            .foregroundStyle(Theme.ink)
                            .textSelection(.enabled)
                    }
                }
            }
        }
        .navigationTitle("观测时间线")
        .onReceive(timer) { _ in tick += 1 }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    UIPasteboard.general.string = ObsBus.shared.exportText()
                } label: {
                    Label("导出", systemImage: "doc.on.clipboard")
                }
            }
        }
    }
}
