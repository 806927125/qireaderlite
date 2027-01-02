import Foundation
import Compression

// =============================================================================
// ⭐⭐⭐⭐⭐ **极简 zip 解包**（build 1093 · .qitheme 主题包导入用）⭐⭐⭐⭐⭐
//
//   ⚠️ 为什么自己写：宿主 target 没有直接链 ZIPFoundation（那是 vendor 包的依赖）
//   ⇒ 走系统自带的 Compression（VideoJSRuntime 的 gunzip 已经证过：COMPRESSION_ZLIB = 裸 DEFLATE）
//   ⇒ 只读中央目录 + 本地头，支持 stored(0) / deflate(8)，够解 .qitheme 这种标准 zip
//   ⚠️ 不处理 zip64 / 加密 / 分卷（主题包用不到；遇到 ⇒ 该条目跳过，不整包崩）
// =============================================================================

enum QiThemeArchive {
    struct Entry {
        let path: String
        let data: Data
    }

    /// 把 zip 解成条目列表（跳过目录 / __MACOSX / 点文件；解析失败 ⇒ nil）
    static func entries(from archive: Data) -> [Entry]? {
        let bytes = [UInt8](archive)
        guard bytes.count > 22 else { return nil }

        // ① End of central directory（从尾部往前找 0x06054b50）
        var eocd = -1
        let minPos = max(0, bytes.count - 22 - 65535)
        var i = bytes.count - 22
        while i >= minPos {
            if bytes[i] == 0x50, bytes[i + 1] == 0x4B, bytes[i + 2] == 0x05, bytes[i + 3] == 0x06 {
                eocd = i
                break
            }
            i -= 1
        }
        guard eocd >= 0 else { return nil }

        let total = Int(u16(bytes, eocd + 10))
        let cdOffset = Int(u32(bytes, eocd + 16))
        guard cdOffset > 0, cdOffset < bytes.count else { return nil }

        // ② 遍历中央目录（每项 46 字节 + 名字 + 扩展 + 注释）
        var out: [Entry] = []
        var p = cdOffset
        for _ in 0..<total {
            guard p + 46 <= bytes.count, u32(bytes, p) == 0x02014B50 else { break }
            let method = Int(u16(bytes, p + 10))
            let compSize = Int(u32(bytes, p + 20))
            let uncompSize = Int(u32(bytes, p + 24))
            let nameLen = Int(u16(bytes, p + 28))
            let extraLen = Int(u16(bytes, p + 30))
            let commentLen = Int(u16(bytes, p + 32))
            let localOff = Int(u32(bytes, p + 42))
            guard p + 46 + nameLen <= bytes.count else { break }
            let path = String(decoding: bytes[(p + 46)..<(p + 46 + nameLen)], as: UTF8.self)
            p += 46 + nameLen + extraLen + commentLen

            if path.hasSuffix("/") || path.contains("__MACOSX/") { continue }
            if (path as NSString).lastPathComponent.hasPrefix(".") { continue }
            guard compSize != 0xFFFF_FFFF, uncompSize != 0xFFFF_FFFF else { continue }  // zip64 不支持
            guard localOff + 30 <= bytes.count, u32(bytes, localOff) == 0x04034B50 else { continue }
            let lNameLen = Int(u16(bytes, localOff + 26))
            let lExtraLen = Int(u16(bytes, localOff + 28))
            let dataStart = localOff + 30 + lNameLen + lExtraLen
            guard dataStart >= 0, dataStart + compSize <= bytes.count else { continue }
            let raw = Array(bytes[dataStart..<(dataStart + compSize)])

            let data: Data?
            if method == 0 {
                data = Data(raw)
            } else if method == 8 {
                data = inflateRaw(raw)
            } else {
                data = nil
            }
            if let data { out.append(Entry(path: path, data: data)) }
        }
        return out.isEmpty ? nil : out
    }

    // MARK: - 小端读数

    private static func u16(_ b: [UInt8], _ at: Int) -> UInt16 {
        guard at >= 0, at + 1 < b.count else { return 0 }
        return UInt16(b[at]) | UInt16(b[at + 1]) << 8
    }

    private static func u32(_ b: [UInt8], _ at: Int) -> UInt32 {
        guard at >= 0, at + 3 < b.count else { return 0 }
        return UInt32(b[at]) | UInt32(b[at + 1]) << 8 | UInt32(b[at + 2]) << 16 | UInt32(b[at + 3]) << 24
    }

    // MARK: - 裸 DEFLATE 解压（与 VideoJSRuntime.inflateRaw 同款：compression_stream + COMPRESSION_ZLIB）

    private static func inflateRaw(_ input: [UInt8]) -> Data? {
        guard !input.isEmpty else { return Data() }
        let stream = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { stream.deallocate() }
        guard compression_stream_init(stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else { return nil }
        defer { compression_stream_destroy(stream) }
        let bufferSize = 64 * 1024
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { buffer.deallocate() }
        var out = Data()
        var status: compression_status = COMPRESSION_STATUS_OK
        input.withUnsafeBufferPointer { source in
            guard let base = source.baseAddress else { return }
            stream.pointee.src_ptr = base
            stream.pointee.src_size = input.count
            while true {
                stream.pointee.dst_ptr = buffer
                stream.pointee.dst_size = bufferSize
                status = compression_stream_process(stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let produced = bufferSize - stream.pointee.dst_size
                if produced > 0 { out.append(contentsOf: UnsafeBufferPointer(start: buffer, count: produced)) }
                if status != COMPRESSION_STATUS_OK { break }
                if stream.pointee.src_size == 0 && produced == 0 { break }
            }
        }
        if out.isEmpty && status != COMPRESSION_STATUS_END { return nil }
        return out
    }
}
