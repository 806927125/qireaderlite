import Foundation
import UIKit
import UniformTypeIdentifiers

// ══════════════════════════════════════════════════════════════════
//  ⭐⭐⭐⭐⭐ **文件选择器（UIKit 版）** ⭐⭐⭐⭐⭐
//
//  2026-12-06 用户：「文件管理的文件导不进去……是点了没反应，导入书源那里也是一样的」
//
//  ⚠️⚠️⚠️ **为什么把 SwiftUI 的 .fileImporter 全线换掉**
//    Apple 开发者论坛 775056（真机 iPhone 实证，一年多没修）：
//      「.fileImporter 在模拟器 / Mac Catalyst / iPad 上都正常，
//        **唯独真机 iPhone 上：选择器弹得出来，但点文件没有任何反应、
//        sheet 不关、回调永远不触发**；
//        同一个 App 换成 UIKit 的 UIDocumentPickerViewController 就完全正常。」
//    ⇒ 轻阅四处导入（书源 / 主题包 / 主题素材 / 壁纸）**全部**走这里
//      ⇒ **通则**，不是给某一个入口打补丁 ⭐⭐⭐
//
//  ⚠️ 顺带消失的两个 .fileImporter 老坑：
//    ① 下滑关闭时 isPresented **不会复位** ⇒ 下次要按两下才弹得出来
//    ② 首次弹出可能是**一片空白**
//
//  ⭐ **asCopy: true**：系统把选中的文件**拷进我们的沙盒**再把 URL 给我们
//    ⇒ 不依赖安全作用域 ⇒ iOS 26 上「您无权查看该文件」那类权限问题一并消失 ⭐⭐⭐
//    （读之前仍然开一次安全作用域 —— 多一层不亏）
// ══════════════════════════════════════════════════════════════════

@MainActor
enum FilePicker {

    /// 正在弹出的选择器的委托。
    /// ⚠️ **必须强引用**：UIDocumentPickerViewController.delegate 是 weak
    ///   ⇒ 委托一释放 ⇒ 回调永远不来（表现和「点了没反应」一模一样）⭐⭐⭐
    private static var live: [PickerDelegate] = []

    /// 弹出系统文件选择器（**谁调都行**：内部自己切主线程，和 Toast.show 同一套）
    /// - Parameters:
    ///   - types: 允许的类型；**空数组 = 任意文件**
    ///   - allowsMultiple: 是否可多选
    ///   - onPick: 选完（主线程）
    ///   - onCancel: 用户取消
    nonisolated static func present(types: [UTType] = [],
                                    allowsMultiple: Bool = false,
                                    onPick: @escaping @MainActor ([URL]) -> Void,
                                    onCancel: (@MainActor () -> Void)? = nil) {
        // ⭐ toolbar Menu 里的按钮：菜单**正在收起**的那一瞬间 present 会被系统静默丢掉
        //   ⇒ 先让菜单收完（0.35s）再弹；真弹失败了还会自动重试（见 attempt）⭐⭐⭐
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            MainActor.assumeIsolated {
                FilePicker.attempt(types: types, allowsMultiple: allowsMultiple, attempt: 0,
                                   onPick: onPick, onCancel: onCancel)
            }
        }
    }

    private static func attempt(types: [UTType],
                                allowsMultiple: Bool,
                                attempt: Int,
                                onPick: @escaping @MainActor ([URL]) -> Void,
                                onCancel: (@MainActor () -> Void)?) {
        guard let host = topViewController() else {
            engineLog("[文件选择] 找不到可弹窗的视图控制器")
            Toast.show("打不开文件选择器（没有可用窗口）")
            return
        }
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: types.isEmpty ? [.item] : types,
            asCopy: true)
        picker.allowsMultipleSelection = allowsMultiple
        let delegate = PickerDelegate(onPick: onPick, onCancel: onCancel)
        picker.delegate = delegate
        live.append(delegate)
        host.present(picker, animated: true)

        // ⭐ 校验「真的弹出来了没有」；没弹出来就重试（最多 3 次）
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            MainActor.assumeIsolated {
                // 已经弹出来了（我们的，或别的什么）⇒ 别碰
                guard host.presentedViewController == nil else { return }
                guard attempt < 3 else {
                    engineLog("[文件选择] 连续 3 次都弹不出来")
                    Toast.show("打不开文件选择器，请再点一次")
                    FilePicker.retire(delegate)
                    return
                }
                FilePicker.attempt(types: types, allowsMultiple: allowsMultiple, attempt: attempt + 1,
                                   onPick: onPick, onCancel: onCancel)
            }
        }
    }

    /// 当前最顶层的视图控制器（**跳过正在关闭的那一层**，否则会弹到已经消失的控制器上）
    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap { $0.windows }
        let window = windows.first { $0.isKeyWindow } ?? windows.first
        var vc = window?.rootViewController
        while let next = vc?.presentedViewController, !next.isBeingDismissed {
            vc = next
        }
        return vc
    }

    fileprivate static func retire(_ delegate: PickerDelegate) {
        live.removeAll { $0 === delegate }
    }
}

/// 选择器回调
@MainActor
final class PickerDelegate: NSObject, UIDocumentPickerDelegate {
    private let onPick: @MainActor ([URL]) -> Void
    private let onCancel: (@MainActor () -> Void)?

    init(onPick: @escaping @MainActor ([URL]) -> Void, onCancel: (@MainActor () -> Void)?) {
        self.onPick = onPick
        self.onCancel = onCancel
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        FilePicker.retire(self)
        guard !urls.isEmpty else {
            onCancel?()
            return
        }
        let names = urls.map { $0.lastPathComponent }.joined(separator: ", ")
        engineLog("[文件选择] 选中 \(urls.count) 个：\(names)")
        onPick(urls)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        FilePicker.retire(self)
        engineLog("[文件选择] 用户取消")
        onCancel?()
    }
}
