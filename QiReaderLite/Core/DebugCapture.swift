import Foundation

// ⭐⭐⭐⭐⭐ 移植自 Leaflow（github.com/xekleey/Leaflow）`ReadMain/Core/SourceParser/DebugCapture.swift`（build 1065）
//   · ParseStep / ParseStepResult / ParseDiagnostic / DebugCapture（原始响应 / 未渲染正文 / JS console / 诊断）
//   ⚠️ 唯一改动：原版 `LegadoWebBookClient.setDebugRecordingEnabled(enabled)` 是 JVM 引擎的开关
//      ⇒ 这里换成 `DebugCapture.onRecordingChanged` 钩子（宿主想同步给引擎就挂上；不挂也不影响捕获）

// MARK: - Parse Diagnostic Types

/// 解析步骤分类
nonisolated enum ParseStep: String, Sendable {
    case httpRequest    = "HTTP请求"
    case ruleExecution  = "规则执行"
    case jsExecution    = "JS执行"
    case webViewRequest = "WebView请求"
    case contentDecode  = "内容解码"
    case loginCheck     = "登录检查"
}

/// 解析步骤结果
nonisolated enum ParseStepResult: Sendable {
    /// 成功，附带产出数量（如匹配条数、字符数）
    case success(count: Int)
    /// 无结果（规则未匹配、空响应等）
    case empty
    /// 出错，附带错误描述
    case error(String)
}

/// 单步解析诊断记录
nonisolated struct ParseDiagnostic: Sendable {
    let step: ParseStep
    let rule: String?
    let result: ParseStepResult
    let duration: TimeInterval
    let timestamp: Date

    init(step: ParseStep, rule: String? = nil, result: ParseStepResult, duration: TimeInterval) {
        self.step = step
        self.rule = rule
        self.result = result
        self.duration = duration
        self.timestamp = Date()
    }

    var estimatedCharacterCount: Int {
        let ruleChars = rule?.count ?? 0
        let resultChars: Int
        switch result {
        case let .success(count):
            resultChars = String(count).count + 8
        case .empty:
            resultChars = 5
        case let .error(message):
            resultChars = message.count + 6
        }
        return step.rawValue.count + ruleChars + resultChars + 24
    }
}

// MARK: - Debug Capture

/// 调试模式下的原始响应/正文/JS日志捕获器
nonisolated final class DebugCapture: @unchecked Sendable {
    private struct State: Sendable {
        var enabled = false
        var lastRawResponse: String?
        var lastRawContent: String?
        var jsConsoleLogs: [String] = []
        var jsConsoleLogChars = 0
        var diagnostics: [ParseDiagnostic] = []
        var diagnosticChars = 0
    }

    private let maxJsConsoleLogs = 200
    private let maxJsConsoleLogChars = 128_000
    private let maxDiagnostics = 300
    private let maxDiagnosticChars = 128_000

    struct Snapshot: Sendable {
        let enabled: Bool
        let rawResponseChars: Int
        let rawContentChars: Int
        let jsLogCount: Int
        let jsLogChars: Int
        let diagnosticCount: Int
        let diagnosticChars: Int

        func extraParts(prefix: String = "capture") -> [String] {
            [
                "\(prefix)Enabled=\(enabled ? 1 : 0)",
                "\(prefix)ResponseChars=\(rawResponseChars)",
                "\(prefix)ContentChars=\(rawContentChars)",
                "\(prefix)JsLogs=\(jsLogCount)",
                "\(prefix)JsChars=\(jsLogChars)",
                "\(prefix)Diagnostics=\(diagnosticCount)",
                "\(prefix)DiagnosticChars=\(diagnosticChars)"
            ]
        }
    }

    static let shared = DebugCapture()
    private init() {}

    /// ⭐ 原版是 `LegadoWebBookClient.setDebugRecordingEnabled(enabled)`（JVM 引擎开关）
    ///   ⇒ 这里留钩子：宿主（或测试）想同步知道开关变了就挂上
    nonisolated(unsafe) static var onRecordingChanged: (@Sendable (Bool) -> Void)?

    private let state = LockedState(State())

    /// 开启/关闭原始响应捕获
    func setEnabled(_ enabled: Bool) {
        state.withValue { state in
            state.enabled = enabled
            if !enabled {
                state.lastRawResponse = nil
                state.lastRawContent = nil
                state.jsConsoleLogs.removeAll(keepingCapacity: false)
                state.jsConsoleLogChars = 0
                state.diagnostics.removeAll(keepingCapacity: false)
                state.diagnosticChars = 0
            }
        }
        Self.onRecordingChanged?(enabled)
    }

    var isEnabled: Bool {
        state.withValue { $0.enabled }
    }

    func snapshot() -> Snapshot {
        state.withValue { state in
            Snapshot(
                enabled: state.enabled,
                rawResponseChars: state.lastRawResponse?.count ?? 0,
                rawContentChars: state.lastRawContent?.count ?? 0,
                jsLogCount: state.jsConsoleLogs.count,
                jsLogChars: state.jsConsoleLogChars,
                diagnosticCount: state.diagnostics.count,
                diagnosticChars: state.diagnosticChars
            )
        }
    }

    /// 存储原始响应（HTTP 响应体）
    func storeResponse(_ response: String) {
        state.withValue { state in
            if state.enabled {
                state.lastRawResponse = response
            }
        }
    }

    /// 存储未渲染正文（规则提取后、格式化前的原始内容）
    func storeRawContent(_ content: String) {
        state.withValue { state in
            if state.enabled {
                state.lastRawContent = content
            }
        }
    }

    /// 追加一条 JS 控制台日志
    func appendJsLog(_ message: String) {
        state.withValue { state in
            if state.enabled {
                state.jsConsoleLogs.append(message)
                state.jsConsoleLogChars += message.count
                while state.jsConsoleLogs.count > maxJsConsoleLogs || state.jsConsoleLogChars > maxJsConsoleLogChars {
                    guard !state.jsConsoleLogs.isEmpty else {
                        state.jsConsoleLogChars = 0
                        break
                    }
                    let removed = state.jsConsoleLogs.removeFirst()
                    state.jsConsoleLogChars = max(0, state.jsConsoleLogChars - removed.count)
                }
            }
        }
    }

    /// 读取并清除上一次捕获的原始响应
    func consumeLastRawResponse() -> String? {
        state.withValue { state in
            let value = state.lastRawResponse
            state.lastRawResponse = nil
            return value
        }
    }

    /// 读取并清除上一次捕获的未渲染正文
    func consumeLastRawContent() -> String? {
        state.withValue { state in
            let value = state.lastRawContent
            state.lastRawContent = nil
            return value
        }
    }

    /// 读取并清除已捕获的 JS 控制台日志
    func consumeJsConsoleLogs() -> [String] {
        state.withValue { state in
            let value = state.jsConsoleLogs
            state.jsConsoleLogs.removeAll(keepingCapacity: false)
            state.jsConsoleLogChars = 0
            return value
        }
    }

    // MARK: - Diagnostics

    /// 记录一条解析诊断（仅 debug 模式下记录）
    func recordDiagnostic(_ diagnostic: ParseDiagnostic) {
        state.withValue { state in
            if state.enabled {
                state.diagnostics.append(diagnostic)
                state.diagnosticChars += diagnostic.estimatedCharacterCount
                while state.diagnostics.count > maxDiagnostics || state.diagnosticChars > maxDiagnosticChars {
                    guard !state.diagnostics.isEmpty else {
                        state.diagnosticChars = 0
                        break
                    }
                    let removed = state.diagnostics.removeFirst()
                    state.diagnosticChars = max(0, state.diagnosticChars - removed.estimatedCharacterCount)
                }
            }
        }
    }

    /// 读取并清除诊断记录
    func consumeDiagnostics() -> [ParseDiagnostic] {
        state.withValue { state in
            let value = state.diagnostics
            state.diagnostics.removeAll(keepingCapacity: false)
            state.diagnosticChars = 0
            return value
        }
    }
}
