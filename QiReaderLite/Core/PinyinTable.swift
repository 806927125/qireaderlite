import Foundation

// ⭐⭐ 汉字注音表（build 1033）⭐⭐
//
// 资源：`QiReaderLite/Resources/PinyinTable.json`（format/base/count/readings）
//   readings = 按码位顺序用逗号拼的一长串（下标 = 码位 - base，空串 = 没收录）
//   数据来自 mozillazg/pinyin-data（MIT）⇒ 取每个字的**最常用读音**（多音字只给第一个）
//
// ⚠️ 为什么自带表、不用系统的 CFStringTransform：
//   那是 Apple 平台才有（`canImport(CoreFoundation)`）⇒ Linux 沙盒编不到也测不到
//   ⇒ 自带表 = 沙盒能真编真测 ⇒ 读音不对一眼可见；而且两条渲染路（原生/网页）吃同一份 ⭐

enum PinyinTable {
    /// CJK 统一汉字基本区起点
    static let base: UInt32 = 0x4E00
    /// 基本区字数（U+4E00...U+9FFF）
    static let span: Int = 0x9FFF - 0x4E00 + 1

    /// 「〇」不在基本区（U+3007）⇒ 单独补一个
    static let specials: [Character: String] = ["〇": "líng"]

    /// 读音表（懒加载；资源不在 ⇒ 空表 ⇒ 注音功能静默不生效，不崩）
    static let readings: [String] = loadBundled() ?? []

    /// 解析资源（纯函数 ⇒ 门禁能真测）
    static func decode(_ data: Data) -> [String]? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let text = root["readings"] as? String,
              let base = (root["base"] as? NSNumber)?.uint32Value, base == PinyinTable.base,
              let count = (root["count"] as? NSNumber)?.intValue, count > 0 else { return nil }
        let tokens = text.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        guard tokens.count >= count else { return nil }
        return Array(tokens.prefix(count))
    }

    private static func loadBundled() -> [String]? {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let url = bundle.url(forResource: "PinyinTable", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return decode(data)
    }

    /// 单字读音（只认基本区 + 〇；别的字返回 nil）
    static func reading(for char: Character) -> String? {
        if let special = specials[char] { return special }
        guard char.unicodeScalars.count == 1, let scalar = char.unicodeScalars.first else { return nil }
        let value = scalar.value
        guard value >= base, Int(value - base) < readings.count else { return nil }
        let text = readings[Int(value - base)]
        return text.isEmpty ? nil : text
    }

    /// 用注入的表取读音（门禁里用小夹具真跑）
    static func reading(for char: Character, in table: [String]) -> String? {
        if let special = specials[char] { return special }
        guard char.unicodeScalars.count == 1, let scalar = char.unicodeScalars.first else { return nil }
        let value = scalar.value
        guard value >= base, Int(value - base) < table.count else { return nil }
        let text = table[Int(value - base)]
        return text.isEmpty ? nil : text
    }
}
