import Foundation
import ChaiyueReaderKit

// ⭐⭐⭐ 轻阅加的（**不是柴阅上游的文件**）：汉字注音的对外桥（build 1033）⭐⭐⭐
//
// 为什么要它：读音表在**宿主 App**（`QiReaderLite/Core/PinyinTable.swift` + 资源 PinyinTable.json）
//   ⇒ 排图层（ChaiyueReaderKit）拿不到 ⇒ 宿主进阅读器时把「读音函数」注进来
//   ⇒ 排图层自己读开关（UserDefaults 的 `reader.pinyin`，跟宿主设置页同一个键）
public enum ReaderPinyin {
    /// 宿主注入：给定文本 → 要注音的 (UTF-16 区间, 读音)
    public static func install(readings: @escaping (String) -> [(NSRange, String)]) {
        ReaderRuby.readings = readings
    }

    /// 当前是不是开着（宿主界面想显示状态时可读）
    public static var isEnabled: Bool { ReaderRuby.isEnabled }
}
