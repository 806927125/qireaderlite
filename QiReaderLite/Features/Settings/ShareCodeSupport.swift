import Foundation

// ⭐⭐⭐ 配置分享码 · 应用层（build 1046 · P4 第 2 项）⭐⭐⭐
//
// 收集 / 回写「白名单里的设置键」（键表在 Core/ShareCode.swift）
//   · 只写白名单里的键 ⇒ 分享码里就算夹了别的键也写不进来
//   · 数字 / 布尔 / 字符串统一按 Double → String 回写（@AppStorage 读 bool / double / int 都能吃 NSNumber）

@MainActor
enum ShareCodeSupport {
    static func collect() -> [String: String] {
        let d = UserDefaults.standard
        var out: [String: String] = [:]
        for k in ShareCode.allowedKeys {
            guard let obj = d.object(forKey: k) else { continue }
            if let s = obj as? String {
                out[k] = s
            } else if let n = obj as? NSNumber {
                out[k] = n.stringValue
            }
        }
        return out
    }

    @discardableResult
    static func apply(_ dict: [String: String]) -> Int {
        let d = UserDefaults.standard
        var n = 0
        for (k, v) in dict where ShareCode.allowedKeys.contains(k) {
            if let dv = Double(v) {
                d.set(dv, forKey: k)
            } else {
                d.set(v, forKey: k)
            }
            n += 1
        }
        return n
    }
}
