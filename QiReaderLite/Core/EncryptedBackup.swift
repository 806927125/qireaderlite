import Foundation

// ⭐⭐⭐ 加密备份（build 1046 · 2026-12-27「全做」清单 P4 第 7 项）⭐⭐⭐
//
// 一句话：密码加密的备份文件 / 分享文本，密码不对就解不开（连「是不是 backup」都不暴露）
//   格式："QYB1" 魔数 + 16 字节盐 + AES-128-CTR 密文
//   · 密钥：SHA-512(密码 + 盐) 迭代 4096 次 → 取前 16 字节（IV 用盐本身）
//   · 明文 = 8 字节校验（SHA-512(明文) 前 8 字节）+ 真明文 ⇒ 密码错 ⇒ 校验不过 ⇒ nil
//   · 密码学件复用 Core/HongguoCrypto.swift（HGSHA512 / HGAES128，纯 Swift）
//
// ⚠️ 这是家用级别的保护（防别人随手打开备份）；不是军规级别的密钥管理
// 纯 Foundation ⇒ 沙盒能真编真测

enum EncryptedBackup {
    static let magic: [UInt8] = [0x51, 0x59, 0x42, 0x31]   // "QYB1"
    static let prefix = "QYB1:"
    static let saltLength = 16
    static let defaultIterations = 4096

    static func randomSalt() -> [UInt8] {
        var rng = SystemRandomNumberGenerator()
        return (0..<saltLength).map { _ in UInt8.random(in: 0...255, using: &rng) }
    }

    /// 密钥派生：迭代 SHA-512(材料 + 密码 + 盐)，取前 16 字节
    static func deriveKey(password: String, salt: [UInt8], iterations: Int = defaultIterations) -> [UInt8] {
        let pw = Array(password.utf8)
        var h = HGSHA512.hash(pw + salt)
        let rounds = max(1, iterations)
        if rounds > 1 {
            for _ in 1..<rounds {
                h = HGSHA512.hash(h + pw + salt)
            }
        }
        return Array(h.prefix(16))
    }

    static func checksum8(_ plain: Data) -> [UInt8] {
        Array(HGSHA512.hash(Array(plain)).prefix(8))
    }

    static func encrypt(_ plain: Data, password: String, salt: [UInt8]? = nil, iterations: Int = defaultIterations) -> Data? {
        guard !password.isEmpty else { return nil }
        let s = salt ?? randomSalt()
        guard s.count == saltLength else { return nil }
        let key = deriveKey(password: password, salt: s, iterations: iterations)
        let framed = checksum8(plain) + Array(plain)
        let cipher = HGAES128.ctrCrypt(framed, key: key, iv: s)
        return Data(magic + s + cipher)
    }

    static func decrypt(_ blob: Data, password: String, iterations: Int = defaultIterations) -> Data? {
        guard !password.isEmpty else { return nil }
        let bytes = Array(blob)
        guard bytes.count > magic.count + saltLength else { return nil }
        guard Array(bytes.prefix(magic.count)) == magic else { return nil }
        let salt = Array(bytes[magic.count..<(magic.count + saltLength)])
        let cipher = Array(bytes[(magic.count + saltLength)...])
        let key = deriveKey(password: password, salt: salt, iterations: iterations)
        let framed = HGAES128.ctrCrypt(cipher, key: key, iv: salt)
        guard framed.count > 8 else { return nil }
        let plain = Data(framed[8...])
        guard Array(framed.prefix(8)) == checksum8(plain) else { return nil }
        return plain
    }

    /// 文件内容 → 可分享的文本（前缀 + base64）
    static func encodeText(_ plain: Data, password: String) -> String? {
        guard let blob = encrypt(plain, password: password) else { return nil }
        return prefix + blob.base64EncodedString()
    }

    static func decodeText(_ text: String, password: String) -> Data? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.hasPrefix(prefix), let blob = Data(base64Encoded: String(t.dropFirst(prefix.count))) else { return nil }
        return decrypt(blob, password: password)
    }
}
