import Foundation
#if canImport(CoreFoundation)
import CoreFoundation   // ⚠️ macOS 上 CFGetTypeID / CFBooleanGetTypeID 要这个导入（CI 实锤）⭐⭐⭐
#endif

// ⭐⭐⭐⭐⭐ **登录头槽（栖阅 §9.2 `loginHeader`）的「形态判定」** —— 宿主侧的**等价实现** ⭐⭐⭐⭐⭐
//
// ⚠️⚠️⚠️ **为什么要有这个**（2026-12-11 真机「登录还是有 bug」根因）⭐⭐⭐
//   同一个槽（键 = `cache_loginHeader_<源URL>`）在**三个地方**被**按三种形态**解读 ⭐⭐⭐：
//     ① 引擎 `headerMap`      → 只认 **JSON 头表**（`{"authorization":"Bearer x"}`）
//     ② 宿主登录态探针        → 只认 **头部行**（`Cookie: sessionid=…`）
//     ③ 宿主 token 诊断 / 自愈 → 只认 **裸 token**（站方 `source.putLoginHeader(token)`）
//   ⇒ **同一个值，三个地方三种结论** ⭐⭐⭐
//   ⇒ 典型症状（用户实证）：源方自己的面板显示「**Token:已就绪 (245)**」，
//      宿主日志却打「⚠️ 登录头不是合法 base64（长度=155 base64=否）」，
//      而站方回的是 **HTTP 403**（**不是**「Token 格式错误」）⇒ **诊断在讲另一件事** ⭐⭐⭐
//
// ⭐⭐⭐ **四种形态**（判定顺序固定）：
//   · `.empty`       —— 空
//   · `.jsonMap`     —— JSON 头表 ⇒ **注入成请求头**（键 = 头名）
//   · `.headerLines` —— 头部行（`名称: 值`，每行一个）⇒ **注入成请求头**
//   · `.token`       —— 裸凭据（站方的 token 本体）⇒ **不注入**
//
// ⚠️⚠️ **裸 token 为什么不注入** ⭐⭐⭐
//   栖阅 §9.2 说 loginHeader「存的是纯字符串，会自动注入到每次请求头」，
//   但**裸 token 没有头名** ⇒ 硬猜一个（Authorization / token / Cookie）会把凭据发到**错误的域名**⇒
//   ⇒ 宁可**不注入**，让**站方自己的 header JS** 去放（那是唯一知道站方要什么头的地方）⭐⭐⭐
//   ⇒ 站方取值口 = `source.getLoginHeader()` ⭐⭐⭐
//
// ⚠️⚠️ **这份是宿主侧副本**（引擎侧权威实现 = `LegadoEngine/Sources/ChaiyueEngine/Support/LoginHeaderShape.swift`）⭐⭐⭐
//   ⇒ 宿主**不能 import 引擎内部类型**（facade 没导出）⇒ 只能各存一份 ⭐⭐⭐
//   ⇒ 门禁 `login-header-shape` 把两份**同时编译、跑同一份语料、逐条比对结果** ⇒ 不会各改各的 ⭐⭐⭐
//   ⚠️ **已知差异**：引擎侧 JSON 用**宽松解析**（站方手写 JSON 也能认），本份用 `JSONSerialization`（标准 JSON）⭐⭐⭐
//     ⇒ 差异只在「JSON 串里有裸控制字符」这种病态情形 ⇒ 语料里显式避开 ⭐⭐⭐
public enum LoginHeaderShape {

    /// 槽的四种形态
    public enum Kind: String {
        /// 空
        case empty
        /// JSON 头表（`{"authorization":"Bearer x"}`）⇒ 注入成请求头
        case jsonMap
        /// 头部行（`Cookie: sessionid=…`，每行一个）⇒ 注入成请求头
        case headerLines
        /// 裸凭据（站方的 token 本体）⇒ **不注入**（没有头名）
        case token
    }

    /// ⭐⭐⭐ **判定形态**（顺序固定：空 → JSON 头表 → 头部行 → 裸凭据）⭐⭐⭐
    public static func classify(_ raw: String?) -> Kind {
        let text = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return .empty }
        // ① JSON 头表：整个是 JSON 对象
        if text.hasPrefix("{"), let map = jsonScalarMap(text), !map.isEmpty { return .jsonMap }
        // ② 头部行：**每一行**都得是「名称: 值」（名称里不许有空白）
        if let pairs = headerLinePairs(text), !pairs.isEmpty { return .headerLines }
        // ③ 其余（JWT / 带引号的 token / 裸 base64 …）⇒ 裸凭据
        return .token
    }

    /// ⭐⭐⭐ **按形态取请求头**（只有 JSON 头表 / 头部行会变成请求头；裸凭据 ⇒ 空）⭐⭐⭐
    public static func headerMap(_ raw: String?) -> [String: String] {
        let text = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        switch classify(raw) {
        case .jsonMap:
            return jsonScalarMap(text) ?? [:]
        case .headerLines:
            var out: [String: String] = [:]
            for (k, v) in headerLinePairs(text) ?? [] { out[k] = v }
            return out
        default:
            // ⭐⭐⭐ 裸凭据**不注入**（没有头名 ⇒ 乱猜会把凭据发到错误的域名）
            return [:]
        }
    }

    /// ⭐⭐⭐ **一行形态描述**（**只说形态 / 长度 / 头名**，绝不吐凭据内容）⭐⭐⭐
    public static func describe(_ raw: String?) -> String {
        let text = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        switch classify(raw) {
        case .empty:
            return "空（站方回「非法请求，请先登录」）"
        case .jsonMap:
            let names = headerMap(raw).keys.sorted().joined(separator: ",")
            return "JSON 头表（头名: \(names.isEmpty ? "无" : names)）长度=\(text.count)"
        case .headerLines:
            let names = headerMap(raw).keys.sorted().joined(separator: ",")
            return "头部行（头名: \(names.isEmpty ? "无" : names)）长度=\(text.count)"
        case .token:
            return "裸凭据（站方 token 本体 ⇒ 站方自己的 header JS 用 source.getLoginHeader() 取）长度=\(text.count)"
        }
    }

    // MARK: - 私有解析

    /// JSON 对象（值都是标量）⇒ [头名: 值]
    private static func jsonScalarMap(_ text: String) -> [String: String]? {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              let dict = obj as? [String: Any] else { return nil }
        var out: [String: String] = [:]
        for (k, v) in dict {
            guard let s = scalarString(v) else { return nil }   // 有对象/数组 ⇒ 不是头表
            out[k] = s
        }
        return out
    }

    private static func scalarString(_ v: Any) -> String? {
        switch v {
        case let s as String: return s
        case let n as NSNumber:
            // ⚠️ Linux 沙盒**没有 CoreFoundation** ⇒ 布尔判定要条件编译（照抄 LenientJSON.numberString）⭐⭐⭐
            #if canImport(Darwin)
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return n.boolValue ? "true" : "false" }
            #endif
            let d = n.doubleValue
            if d.rounded() == d && abs(d) < 1e15 && n.stringValue.range(of: ".") == nil {
                return n.stringValue
            }
            return n.stringValue
        default: return nil
        }
    }

    /// 「名称: 值」每行一个 ⇒ [(头名, 值)]（任一行不合法 ⇒ nil）
    private static func headerLinePairs(_ text: String) -> [(String, String)]? {
        var out: [(String, String)] = []
        for line in text.components(separatedBy: .newlines) {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.isEmpty { continue }
            guard let colon = t.firstIndex(of: ":"), colon != t.startIndex else { return nil }
            let name = String(t[t.startIndex..<colon]).trimmingCharacters(in: .whitespaces)
            let value = String(t[t.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if name.isEmpty || name.contains(where: { $0.isWhitespace }) { return nil }
            out.append((name, value))
        }
        return out.isEmpty ? nil : out
    }
}
