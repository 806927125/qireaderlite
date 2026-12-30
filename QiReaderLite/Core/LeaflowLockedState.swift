import Foundation

// ⭐⭐⭐⭐⭐ 移植自 Leaflow（github.com/xekleey/Leaflow）`ReadMain/Core/SourceParser/LockedState.swift`（build 1065）
//   ⚠️ 原版用 `os.OSAllocatedUnfairLock`（Apple 专用）⇒ 沙盒 Linux 编不了 ⇒ 换 NSLock（语义相同）
nonisolated final class LockedState<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: Value

    init(_ value: Value) { storage = value }

    func withValue<Result>(_ body: (inout Value) throws -> Result) rethrows -> Result {
        lock.lock(); defer { lock.unlock() }
        return try body(&storage)
    }
}

nonisolated final class UncheckedLockedState<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: Value

    init(_ value: Value) { storage = value }

    func withValue<Result>(_ body: (inout Value) throws -> Result) rethrows -> Result {
        lock.lock(); defer { lock.unlock() }
        return try body(&storage)
    }
}
