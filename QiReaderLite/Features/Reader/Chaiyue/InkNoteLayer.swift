import SwiftUI

// ⭐⭐⭐ 手写批注（build 1034）⭐⭐⭐
//
// 链路：阅读器「更多 → 手写批注」（vendor 钩子 ReaderAIAction.onInk）⇒ InkEditCenter.editing = true
//   ⇒ 阅读器整页盖一层画板：手指画（墨黑 / 朱红 / 靛蓝）→ 完成 ⇒ 落盘（Core/ReaderInk.swift）
//   ⇒ 以后翻回这一页：笔迹只读显示（不拦点按、不影响翻页）
//
// 坐标 0…1 归一到整个阅读层；键 = 书 | 章 | 本页稳定起点（vendor 透出来的 app.readerPage）
// ⚠️ 换字号/横竖屏后本页起点偏移可能变 ⇒ 笔迹键变了 ⇒ 那一页的笔迹会看不到（不丢数据，改回去又出来）

// MARK: - 编辑开关（vendor 钩子落这里）

final class InkEditCenter: ObservableObject {
    static let shared = InkEditCenter()
    /// 正在手写（盖着画板）
    @Published var editing = false
}

// MARK: - 落盘仓（写盘走 InkNoteCore）

final class InkNoteStore: ObservableObject {
    static let shared = InkNoteStore()
    /// 每次写盘 +1（视图靠它刷新）
    @Published private(set) var version = 0
    private var map: [String: [InkStroke]] = [:]
    private let fileURL: URL

    init(fileURL: URL = AppPaths.documents.appendingPathComponent("reader_ink.json")) {
        self.fileURL = fileURL
        map = InkNoteCore.decode((try? Data(contentsOf: fileURL)) ?? Data())
    }

    func strokes(for key: String) -> [InkStroke] { map[key] ?? [] }

    func append(_ stroke: InkStroke, for key: String) {
        guard InkNoteCore.append(stroke, to: &map, key: key) else { return }
        persist()
    }

    func undoLast(for key: String) {
        guard InkNoteCore.undoLast(&map, key: key) else { return }
        persist()
    }

    func clear(for key: String) {
        guard InkNoteCore.clear(&map, key: key) else { return }
        persist()
    }

    private func persist() {
        try? InkNoteCore.encode(map).write(to: fileURL, options: .atomic)
        version += 1
    }
}

// MARK: - 调色 / 绘图

enum InkPalette {
    static let count = 3
    static let names = ["墨黑", "朱红", "靛蓝"]

    static func color(_ index: Int) -> Color {
        switch index {
        case 1: return Color(red: 0.84, green: 0.19, blue: 0.16)
        case 2: return Color(red: 0.16, green: 0.36, blue: 0.80)
        default: return Color.primary.opacity(0.88)
        }
    }
}

/// 画布：只读显示已保存的笔迹；editing 时接管手指（DragGesture）画新笔画
struct InkCanvas: View {
    let strokes: [InkStroke]
    let live: InkStroke?
    let editing: Bool
    /// 手指在动：参数 =（这一笔的起点, 当前点, 画布尺寸）—— 起点每次都带 ⇒ 宿主不用猜「是不是第一下」
    let onChanged: (CGPoint, CGPoint, CGSize) -> Void
    let onEnded: () -> Void

    var body: some View {
        GeometryReader { geo in
            if editing {
                canvas
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                onChanged(value.startLocation, value.location, geo.size)
                            }
                            .onEnded { _ in onEnded() }
                    )
            } else {
                canvas.allowsHitTesting(false)
            }
        }
    }

    private var canvas: some View {
        Canvas { context, size in
            for stroke in strokes {
                draw(stroke, in: &context, size: size)
            }
            if let live {
                draw(live, in: &context, size: size)
            }
        }
    }

    private func draw(_ stroke: InkStroke, in context: inout GraphicsContext, size: CGSize) {
        guard !stroke.points.isEmpty else { return }
        var path = Path()
        for (index, point) in stroke.points.enumerated() {
            let at = CGPoint(x: point.x * size.width, y: point.y * size.height)
            if index == 0 { path.move(to: at) } else { path.addLine(to: at) }
        }
        let width = max(1.5, stroke.width * size.width)
        context.stroke(path, with: .color(InkPalette.color(stroke.color)),
                       style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }
}

/// 阅读页上的手写批注层：只读显示本页笔迹；编辑时盖整页画板 + 工具条
///
/// ⚠️ 键 = 书 | 章 | 本页稳定起点（宿主传进来）⇒ 翻页/换章键变了 ⇒ 自动换这一页的笔迹
struct InkLayer: View {
    let key: String
    @ObservedObject private var edit = InkEditCenter.shared
    @ObservedObject private var store = InkNoteStore.shared
    /// 正在画的那一笔
    @State private var live: InkStroke?
    /// 颜色（0 墨黑 / 1 朱红 / 2 靛蓝）
    @State private var color = 0

    /// 线宽（按屏宽的比例）
    private let widthRatio = 0.006

    var body: some View {
        let saved = store.strokes(for: key)
        ZStack(alignment: .top) {
            if edit.editing || !saved.isEmpty {
                InkCanvas(strokes: saved, live: live, editing: edit.editing,
                          onChanged: { start, current, size in
                              paint(from: start, to: current, size: size)
                          },
                          onEnded: { commit() })
            }
            if edit.editing {
                InkToolbar(color: $color, canUndo: !saved.isEmpty,
                           onUndo: { store.undoLast(for: key) },
                           onClear: { store.clear(for: key) },
                           onDone: {
                               edit.editing = false
                               live = nil
                           })
                    .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func point(_ raw: CGPoint, size: CGSize) -> InkPoint {
        InkPoint(x: Double(raw.x) / Double(max(1, size.width)),
                 y: Double(raw.y) / Double(max(1, size.height)))
    }

    private func paint(from start: CGPoint, to current: CGPoint, size: CGSize) {
        var stroke = live ?? InkStroke(points: [point(start, size: size)], width: widthRatio, color: color)
        stroke.points.append(point(current, size: size))
        // ⚠️ 点数封顶：超过上限砍掉前半段（画得再久也不会把 json 吹爆）
        if stroke.points.count > InkNoteCore.maxPointsPerStroke {
            stroke.points.removeFirst(stroke.points.count / 2)
        }
        live = stroke
    }

    private func commit() {
        guard let stroke = live else { return }
        store.append(stroke, for: key)
        live = nil
    }
}

/// 手写时的工具条：颜色 / 撤销 / 清空 / 完成
struct InkToolbar: View {
    @Binding var color: Int
    let canUndo: Bool
    let onUndo: () -> Void
    let onClear: () -> Void
    let onDone: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ForEach(0..<InkPalette.count, id: \.self) { index in
                Button {
                    color = index
                } label: {
                    Circle()
                        .fill(InkPalette.color(index))
                        .frame(width: 22, height: 22)
                        .overlay(Circle().stroke(Color.white.opacity(color == index ? 0.95 : 0.25),
                                                 lineWidth: color == index ? 2 : 1))
                        .frame(width: 34, height: 34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(InkPalette.names[index]))
            }
            Spacer(minLength: 0)
            Button {
                onUndo()
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
            .disabled(!canUndo)
            .opacity(canUndo ? 1 : 0.35)
            .accessibilityLabel(Text("撤销"))
            Button {
                onClear()
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
            .disabled(!canUndo)
            .opacity(canUndo ? 1 : 0.35)
            .accessibilityLabel(Text("清空"))
            Button {
                onDone()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark")
                    Text("完成")
                }
                .font(.system(size: 14, weight: .semibold))
                .padding(.horizontal, 12)
                .frame(height: 34)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("完成手写"))
        }
        .padding(.horizontal, 14)
        .frame(height: 50)
        .glassCapsule()
        .padding(.horizontal, 12)
    }
}
