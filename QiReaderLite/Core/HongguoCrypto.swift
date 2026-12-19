import Foundation

/// ⭐⭐⭐ **红果 App 播放通道 · 纯 Swift 密码学件**（2026-12-19 用户：「给我替换成
/// zfdang/hongguo-open-player 吧，现在这个点击播放提示匿名额度不够」）⭐⭐⭐
///
/// 背景：openhongguo SDK 0.4.1 的播放接口对匿名设备一律空响应（ANONYMOUS_LIMITED，
/// 沙盒 CLI 实测连换 2 台新设备也空）⇒ 播放改走 zfdang 播放器的自建 App 通道：
///   ① ttEncrypt 匿名设备注册（gzip + SHA512 KDF + AES-128-CBC）
///   ② 551 Argus/Ladon 签名（Simon 分组密码 + SM3 + protobuf + AES-128-CBC）
///   ③ spade_a 内容密钥推导 / spade URL 解密
/// 算法按 zfdang/hongguo-open-player（GPL-3.0-only 文件头注明上游）逐字节移植，
/// 全部只依赖 Foundation ⇒ Linux swiftc 可编译，与 Node 参考实现逐向量对拍。
///
/// ⚠️ 这里的常量是协议常量（公开算法参数），不是任何账号凭据。

// MARK: - MD5（纯 Swift，签名/注册都要用）

enum HGMD5 {
    static func hash(_ message: [UInt8]) -> [UInt8] {
        let s: [UInt32] = [7,12,17,22,7,12,17,22,7,12,17,22,7,12,17,22,
                           5,9,14,20,5,9,14,20,5,9,14,20,5,9,14,20,
                           4,11,16,23,4,11,16,23,4,11,16,23,4,11,16,23,
                           6,10,15,21,6,10,15,21,6,10,15,21,6,10,15,21]
        let k: [UInt32] = [
            0xd76aa478,0xe8c7b756,0x242070db,0xc1bdceee,0xf57c0faf,0x4787c62a,0xa8304613,0xfd469501,
            0x698098d8,0x8b44f7af,0xffff5bb1,0x895cd7be,0x6b901122,0xfd987193,0xa679438e,0x49b40821,
            0xf61e2562,0xc040b340,0x265e5a51,0xe9b6c7aa,0xd62f105d,0x02441453,0xd8a1e681,0xe7d3fbc8,
            0x21e1cde6,0xc33707d6,0xf4d50d87,0x455a14ed,0xa9e3e905,0xfcefa3f8,0x676f02d9,0x8d2a4c8a,
            0xfffa3942,0x8771f681,0x6d9d6122,0xfde5380c,0xa4beea44,0x4bdecfa9,0xf6bb4b60,0xbebfbc70,
            0x289b7ec6,0xeaa127fa,0xd4ef3085,0x04881d05,0xd9d4d039,0xe6db99e5,0x1fa27cf8,0xc4ac5665,
            0xf4292244,0x432aff97,0xab9423a7,0xfc93a039,0x655b59c3,0x8f0ccc92,0xffeff47d,0x85845dd1,
            0x6fa87e4f,0xfe2ce6e0,0xa3014314,0x4e0811a1,0xf7537e82,0xbd3af235,0x2ad7d2bb,0xeb86d391]
        var msg = message
        msg.append(0x80)
        while msg.count % 64 != 56 { msg.append(0) }
        let bitLen = UInt64(message.count) * 8
        for i in 0..<8 { msg.append(UInt8((bitLen >> (8 * UInt64(i))) & 0xff)) }
        var a0: UInt32 = 0x67452301, b0: UInt32 = 0xefcdab89, c0: UInt32 = 0x98badcfe, d0: UInt32 = 0x10325476
        for chunk in stride(from: 0, to: msg.count, by: 64) {
            var m = [UInt32](repeating: 0, count: 16)
            for i in 0..<16 {
                let p = chunk + i * 4
                m[i] = UInt32(msg[p]) | UInt32(msg[p+1]) << 8 | UInt32(msg[p+2]) << 16 | UInt32(msg[p+3]) << 24
            }
            var a = a0, b = b0, c = c0, d = d0
            for i in 0..<64 {
                var f: UInt32; var g: Int
                switch i {
                case 0..<16: f = (b & c) | (~b & d); g = i
                case 16..<32: f = (d & b) | (~d & c); g = (5 * i + 1) % 16
                case 32..<48: f = b ^ c ^ d; g = (3 * i + 5) % 16
                default: f = c ^ (b | ~d); g = (7 * i) % 16
                }
                let tmp = d
                d = c; c = b
                let sum = a &+ f &+ k[i] &+ m[g]
                b = b &+ hgRol32(sum, s[i])
                a = tmp
            }
            a0 = a0 &+ a; b0 = b0 &+ b; c0 = c0 &+ c; d0 = d0 &+ d
        }
        var out = [UInt8]()
        for v in [a0, b0, c0, d0] { for i in 0..<4 { out.append(UInt8((v >> (8 * UInt32(i))) & 0xff)) } }
        return out
    }

    static func hex(_ message: [UInt8]) -> String {
        hash(message).map { String(format: "%02x", $0) }.joined()
    }
}

func hgRol32(_ x: UInt32, _ n: UInt32) -> UInt32 {
    let c = n & 31
    if c == 0 { return x }
    return (x << c) | (x >> (32 - c))
}

func hgRol64(_ x: UInt64, _ n: UInt64) -> UInt64 {
    let c = n & 63
    if c == 0 { return x }
    return (x << c) | (x >> (64 - c))
}

func hgRor64(_ x: UInt64, _ n: UInt64) -> UInt64 { hgRol64(x, 64 - (n & 63)) }

// MARK: - SHA512（纯 Swift，ttEncrypt KDF / spade URL 解密要用）

enum HGSHA512 {
    private static let k: [UInt64] = [
        0x428a2f98d728ae22,0x7137449123ef65cd,0xb5c0fbcfec4d3b2f,0xe9b5dba58189dbbc,
        0x3956c25bf348b538,0x59f111f1b605d019,0x923f82a4af194f9b,0xab1c5ed5da6d8118,
        0xd807aa98a3030242,0x12835b0145706fbe,0x243185be4ee4b28c,0x550c7dc3d5ffb4e2,
        0x72be5d74f27b896f,0x80deb1fe3b1696b1,0x9bdc06a725c71235,0xc19bf174cf692694,
        0xe49b69c19ef14ad2,0xefbe4786384f25e3,0x0fc19dc68b8cd5b5,0x240ca1cc77ac9c65,
        0x2de92c6f592b0275,0x4a7484aa6ea6e483,0x5cb0a9dcbd41fbd4,0x76f988da831153b5,
        0x983e5152ee66dfab,0xa831c66d2db43210,0xb00327c898fb213f,0xbf597fc7beef0ee4,
        0xc6e00bf33da88fc2,0xd5a79147930aa725,0x06ca6351e003826f,0x142929670a0e6e70,
        0x27b70a8546d22ffc,0x2e1b21385c26c926,0x4d2c6dfc5ac42aed,0x53380d139d95b3df,
        0x650a73548baf63de,0x766a0abb3c77b2a8,0x81c2c92e47edaee6,0x92722c851482353b,
        0xa2bfe8a14cf10364,0xa81a664bbc423001,0xc24b8b70d0f89791,0xc76c51a30654be30,
        0xd192e819d6ef5218,0xd69906245565a910,0xf40e35855771202a,0x106aa07032bbd1b8,
        0x19a4c116b8d2d0c8,0x1e376c085141ab53,0x2748774cdf8eeb99,0x34b0bcb5e19b48a8,
        0x391c0cb3c5c95a63,0x4ed8aa4ae3418acb,0x5b9cca4f7763e373,0x682e6ff3d6b2b8a3,
        0x748f82ee5defb2fc,0x78a5636f43172f60,0x84c87814a1f0ab72,0x8cc702081a6439ec,
        0x90befffa23631e28,0xa4506cebde82bde9,0xbef9a3f7b2c67915,0xc67178f2e372532b,
        0xca273eceea26619c,0xd186b8c721c0c207,0xeada7dd6cde0eb1e,0xf57d4f7fee6ed178,
        0x06f067aa72176fba,0x0a637dc5a2c898a6,0x113f9804bef90dae,0x1b710b35131c471b,
        0x28db77f523047d84,0x32caab7b40c72493,0x3c9ebe0a15c9bebc,0x431d67c49c100d4c,
        0x4cc5d4becb3e42b6,0x597f299cfc657e2a,0x5fcb6fab3ad6faec,0x6c44198c4a475817]

    static func hash(_ message: [UInt8]) -> [UInt8] {
        var msg = message
        msg.append(0x80)
        while msg.count % 128 != 112 { msg.append(0) }
        // SHA512 长度域是 128 位大端（高 64 位这里恒 0）
        msg += [UInt8](repeating: 0, count: 8)
        let bitLen = UInt64(message.count) * 8
        for i in (0..<8).reversed() { msg.append(UInt8((bitLen >> (8 * UInt64(i))) & 0xff)) }
        var h: [UInt64] = [0x6a09e667f3bcc908,0xbb67ae8584caa73b,0x3c6ef372fe94f82b,0xa54ff53a5f1d36f1,
                           0x510e527fade682d1,0x9b05688c2b3e6c1f,0x1f83d9abfb41bd6b,0x5be0cd19137e2179]
        var w = [UInt64](repeating: 0, count: 80)
        for chunk in stride(from: 0, to: msg.count, by: 128) {
            for i in 0..<16 {
                var v: UInt64 = 0
                for j in 0..<8 { v = (v << 8) | UInt64(msg[chunk + i * 8 + j]) }
                w[i] = v
            }
            for i in 16..<80 {
                let s0 = hgRor64(w[i-15], 1) ^ hgRor64(w[i-15], 8) ^ (w[i-15] >> 7)
                let s1 = hgRor64(w[i-2], 19) ^ hgRor64(w[i-2], 61) ^ (w[i-2] >> 6)
                w[i] = w[i-16] &+ s0 &+ w[i-7] &+ s1
            }
            var a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], hh = h[7]
            for i in 0..<80 {
                let s1 = hgRor64(e, 14) ^ hgRor64(e, 18) ^ hgRor64(e, 41)
                let ch = (e & f) ^ (~e & g)
                let t1 = hh &+ s1 &+ ch &+ k[i] &+ w[i]
                let s0 = hgRor64(a, 28) ^ hgRor64(a, 34) ^ hgRor64(a, 39)
                let maj = (a & b) ^ (a & c) ^ (b & c)
                let t2 = s0 &+ maj
                hh = g; g = f; f = e; e = d &+ t1
                d = c; c = b; b = a; a = t1 &+ t2
            }
            h[0] = h[0] &+ a; h[1] = h[1] &+ b; h[2] = h[2] &+ c; h[3] = h[3] &+ d
            h[4] = h[4] &+ e; h[5] = h[5] &+ f; h[6] = h[6] &+ g; h[7] = h[7] &+ hh
        }
        var out = [UInt8]()
        for v in h { for i in (0..<8).reversed() { out.append(UInt8((v >> (8 * UInt64(i))) & 0xff)) } }
        return out
    }
}

// MARK: - SM3（GB/T 32905，Argus 的 query/body 摘要）

enum HGSM3 {
    static func hash(_ input: [UInt8]) -> [UInt8] {
        var data = input
        data.append(0x80)
        while data.count % 64 != 56 { data.append(0) }
        let bitLen = UInt64(input.count) * 8
        for i in (0..<8).reversed() { data.append(UInt8((bitLen >> (8 * UInt64(i))) & 0xff)) }
        var state: [UInt32] = [0x7380166f,0x4914b2b9,0x172442d7,0xda8a0600,0xa96f30bc,0x163138aa,0xe38dee4d,0xb0fb0e4e]
        var words = [UInt32](repeating: 0, count: 68)
        for offset in stride(from: 0, to: data.count, by: 64) {
            for i in 0..<16 {
                let p = offset + i * 4
                words[i] = UInt32(data[p]) << 24 | UInt32(data[p+1]) << 16 | UInt32(data[p+2]) << 8 | UInt32(data[p+3])
            }
            for i in 16..<68 {
                let x = words[i-16] ^ words[i-9] ^ hgRol32(words[i-3], 15)
                words[i] = x ^ hgRol32(x, 15) ^ hgRol32(x, 23) ^ hgRol32(words[i-13], 7) ^ words[i-6]
            }
            var a = state[0], b = state[1], c = state[2], d = state[3]
            var e = state[4], f = state[5], g = state[6], h = state[7]
            for i in 0..<64 {
                // ⚠️ 参考实现对常量也做 rol(i)，i≥32 时按 i&31 回绕 ⇒ 这里保持一致
                let t: UInt32 = i < 16 ? 0x79cc4519 : 0x7a879d8a
                let a12 = hgRol32(a, 12)
                let s1 = hgRol32(a12 &+ e &+ hgRol32(t, UInt32(i)), 7)
                let s2 = s1 ^ a12
                let ff: UInt32 = i < 16 ? a ^ b ^ c : (a & b) | (a & c) | (b & c)
                let gg: UInt32 = i < 16 ? e ^ f ^ g : (e & f) | (~e & g)
                let t1 = ff &+ d &+ s2 &+ (words[i] ^ words[i+4])
                let t2 = gg &+ h &+ s1 &+ words[i]
                d = c; c = hgRol32(b, 9); b = a; a = t1
                h = g; g = hgRol32(f, 19); f = e
                e = t2 ^ hgRol32(t2, 9) ^ hgRol32(t2, 17)
            }
            let next = [a, b, c, d, e, f, g, h]
            for i in 0..<8 { state[i] ^= next[i] }
        }
        var out = [UInt8]()
        for v in state { for i in (0..<4).reversed() { out.append(UInt8((v >> (8 * UInt32(i))) & 0xff)) } }
        return out
    }
}

// MARK: - AES-128（纯 Swift：CBC 加/解密 + CTR；MP4 解密和签名都要用）

enum HGAES128 {
    private static let sbox: [UInt8] = [
        0x63,0x7c,0x77,0x7b,0xf2,0x6b,0x6f,0xc5,0x30,0x01,0x67,0x2b,0xfe,0xd7,0xab,0x76,
        0xca,0x82,0xc9,0x7d,0xfa,0x59,0x47,0xf0,0xad,0xd4,0xa2,0xaf,0x9c,0xa4,0x72,0xc0,
        0xb7,0xfd,0x93,0x26,0x36,0x3f,0xf7,0xcc,0x34,0xa5,0xe5,0xf1,0x71,0xd8,0x31,0x15,
        0x04,0xc7,0x23,0xc3,0x18,0x96,0x05,0x9a,0x07,0x12,0x80,0xe2,0xeb,0x27,0xb2,0x75,
        0x09,0x83,0x2c,0x1a,0x1b,0x6e,0x5a,0xa0,0x52,0x3b,0xd6,0xb3,0x29,0xe3,0x2f,0x84,
        0x53,0xd1,0x00,0xed,0x20,0xfc,0xb1,0x5b,0x6a,0xcb,0xbe,0x39,0x4a,0x4c,0x58,0xcf,
        0xd0,0xef,0xaa,0xfb,0x43,0x4d,0x33,0x85,0x45,0xf9,0x02,0x7f,0x50,0x3c,0x9f,0xa8,
        0x51,0xa3,0x40,0x8f,0x92,0x9d,0x38,0xf5,0xbc,0xb6,0xda,0x21,0x10,0xff,0xf3,0xd2,
        0xcd,0x0c,0x13,0xec,0x5f,0x97,0x44,0x17,0xc4,0xa7,0x7e,0x3d,0x64,0x5d,0x19,0x73,
        0x60,0x81,0x4f,0xdc,0x22,0x2a,0x90,0x88,0x46,0xee,0xb8,0x14,0xde,0x5e,0x0b,0xdb,
        0xe0,0x32,0x3a,0x0a,0x49,0x06,0x24,0x5c,0xc2,0xd3,0xac,0x62,0x91,0x95,0xe4,0x79,
        0xe7,0xc8,0x37,0x6d,0x8d,0xd5,0x4e,0xa9,0x6c,0x56,0xf4,0xea,0x65,0x7a,0xae,0x08,
        0xba,0x78,0x25,0x2e,0x1c,0xa6,0xb4,0xc6,0xe8,0xdd,0x74,0x1f,0x4b,0xbd,0x8b,0x8a,
        0x70,0x3e,0xb5,0x66,0x48,0x03,0xf6,0x0e,0x61,0x35,0x57,0xb9,0x86,0xc1,0x1d,0x9e,
        0xe1,0xf8,0x98,0x11,0x69,0xd9,0x8e,0x94,0x9b,0x1e,0x87,0xe9,0xce,0x55,0x28,0xdf,
        0x8c,0xa1,0x89,0x0d,0xbf,0xe6,0x42,0x68,0x41,0x99,0x2d,0x0f,0xb0,0x54,0xbb,0x16]
    private static let rsbox: [UInt8] = {
        var inv = [UInt8](repeating: 0, count: 256)
        for i in 0..<256 { inv[Int(sbox[i])] = UInt8(i) }
        return inv
    }()
    private static let rcon: [UInt8] = [0x01,0x02,0x04,0x08,0x10,0x20,0x40,0x80,0x1b,0x36]

    private static func xtime(_ x: UInt8) -> UInt8 {
        (x << 1) ^ ((x & 0x80) != 0 ? 0x1b : 0)
    }

    private static func expandKey(_ key: [UInt8]) -> [UInt8] {
        var w = key
        for i in 4..<44 {
            var t = Array(w[(i-1)*4..<(i-1)*4+4])
            if i % 4 == 0 {
                t = [t[1], t[2], t[3], t[0]].map { sbox[Int($0)] }
                t[0] ^= rcon[i/4 - 1]
            }
            for j in 0..<4 { w.append(w[(i-4)*4 + j] ^ t[j]) }
        }
        return w
    }

    private static func addRoundKey(_ b: inout [UInt8], _ w: [UInt8], _ round: Int) {
        for i in 0..<16 { b[i] ^= w[round * 16 + i] }
    }

    private static func shiftRows(_ b: inout [UInt8]) {
        let o = b
        for r in 1..<4 {
            for c in 0..<4 { b[r + 4*c] = o[r + 4*((c + r) % 4)] }
        }
    }

    private static func invShiftRows(_ b: inout [UInt8]) {
        let o = b
        for r in 1..<4 {
            for c in 0..<4 { b[r + 4*((c + r) % 4)] = o[r + 4*c] }
        }
    }

    private static func mixColumns(_ b: inout [UInt8]) {
        for c in 0..<4 {
            let p = 4*c
            let a0 = b[p], a1 = b[p+1], a2 = b[p+2], a3 = b[p+3]
            b[p]   = xtime(a0) ^ (xtime(a1) ^ a1) ^ a2 ^ a3
            b[p+1] = a0 ^ xtime(a1) ^ (xtime(a2) ^ a2) ^ a3
            b[p+2] = a0 ^ a1 ^ xtime(a2) ^ (xtime(a3) ^ a3)
            b[p+3] = (xtime(a0) ^ a0) ^ a1 ^ a2 ^ xtime(a3)
        }
    }

    private static func invMixColumns(_ b: inout [UInt8]) {
        for c in 0..<4 {
            let p = 4*c
            let a0 = b[p], a1 = b[p+1], a2 = b[p+2], a3 = b[p+3]
            let u0 = xtime(xtime(a0 ^ a2)), u1 = xtime(xtime(a1 ^ a3))
            let t0 = a0 ^ u0, t1 = a1 ^ u1, t2 = a2 ^ u0, t3 = a3 ^ u1
            b[p]   = xtime(t0) ^ (xtime(t1) ^ t1) ^ t2 ^ t3
            b[p+1] = t0 ^ xtime(t1) ^ (xtime(t2) ^ t2) ^ t3
            b[p+2] = t0 ^ t1 ^ xtime(t2) ^ (xtime(t3) ^ t3)
            b[p+3] = (xtime(t0) ^ t0) ^ t1 ^ t2 ^ xtime(t3)
        }
    }

    static func encryptBlock(_ block: [UInt8], roundKeys w: [UInt8]) -> [UInt8] {
        var b = block
        addRoundKey(&b, w, 0)
        for round in 1..<10 {
            for i in 0..<16 { b[i] = sbox[Int(b[i])] }
            shiftRows(&b)
            mixColumns(&b)
            addRoundKey(&b, w, round)
        }
        for i in 0..<16 { b[i] = sbox[Int(b[i])] }
        shiftRows(&b)
        addRoundKey(&b, w, 10)
        return b
    }

    static func decryptBlock(_ block: [UInt8], roundKeys w: [UInt8]) -> [UInt8] {
        var b = block
        addRoundKey(&b, w, 10)
        for round in (1..<10).reversed() {
            invShiftRows(&b)
            for i in 0..<16 { b[i] = rsbox[Int(b[i])] }
            addRoundKey(&b, w, round)
            invMixColumns(&b)
        }
        invShiftRows(&b)
        for i in 0..<16 { b[i] = rsbox[Int(b[i])] }
        addRoundKey(&b, w, 0)
        return b
    }

    /// PKCS7 补齐（参考实现 pad16：整块时也补一整块）
    static func pad16(_ data: [UInt8]) -> [UInt8] {
        let n = 16 - data.count % 16
        return data + [UInt8](repeating: UInt8(n), count: n)
    }

    /// CBC 加密；pkcs7=false 时输入必须已按 16 对齐（Argus 用）
    static func cbcEncrypt(_ data: [UInt8], key: [UInt8], iv: [UInt8], pkcs7: Bool) -> [UInt8] {
        let w = expandKey(key)
        let input = pkcs7 ? pad16(data) : data
        var prev = iv
        var out = [UInt8]()
        for at in stride(from: 0, to: input.count, by: 16) {
            var block = Array(input[at..<at+16])
            for i in 0..<16 { block[i] ^= prev[i] }
            prev = encryptBlock(block, roundKeys: w)
            out += prev
        }
        return out
    }

    /// CBC 解密（不自动去补齐，调用方按参考实现自行处理）
    static func cbcDecrypt(_ data: [UInt8], key: [UInt8], iv: [UInt8]) -> [UInt8] {
        let w = expandKey(key)
        var prev = iv
        var out = [UInt8]()
        for at in stride(from: 0, to: data.count, by: 16) {
            let block = Array(data[at..<at+16])
            var plain = decryptBlock(block, roundKeys: w)
            for i in 0..<16 { plain[i] ^= prev[i] }
            out += plain
            prev = block
        }
        return out
    }

    /// CTR 解密（MP4 样本解密：8 字节 nonce + 8 字节零计数器起步）
    static func ctrCrypt(_ data: [UInt8], key: [UInt8], iv: [UInt8]) -> [UInt8] {
        let w = expandKey(key)
        var counter = iv
        var out = [UInt8]()
        out.reserveCapacity(data.count)
        for at in stride(from: 0, to: data.count, by: 16) {
            let stream = encryptBlock(counter, roundKeys: w)
            let end = min(at + 16, data.count)
            for i in at..<end { out.append(data[i] ^ stream[i - at]) }
            var i = 15
            while i >= 0 {
                counter[i] = counter[i] &+ 1
                if counter[i] != 0 { break }
                i -= 1
            }
        }
        return out
    }
}

// MARK: - Simon 分组密码（Argus protobuf 加密；64/128，72 轮）

enum HGSimon {
    static func keyExpansion(_ key: [UInt64]) -> [UInt64] {
        var expanded = key
        for i in 4..<72 {
            var tmp = hgRor64(expanded[i-1], 3) ^ expanded[i-3]
            tmp ^= hgRor64(tmp, 1)
            let bit = (UInt64(0x3dc94c3a046d678b) >> UInt64((i - 4) % 62)) & 1
            expanded.append(~expanded[i-4] ^ tmp ^ bit ^ 3)
        }
        return expanded
    }

    static func encrypt(_ left: UInt64, _ right: UInt64, key: [UInt64]) -> (UInt64, UInt64) {
        var x = left, y = right
        for roundKey in keyExpansion(key) {
            let previous = y
            y = x ^ (hgRol64(y, 1) & hgRol64(y, 8)) ^ hgRol64(y, 2) ^ roundKey
            x = previous
        }
        return (x, y)
    }
}

// MARK: - protobuf 手写编码器（Argus bean 专用，字段号都是协议钉死的）

struct HGProto {
    private(set) var parts = [UInt8]()

    private static func varint(_ value: UInt64) -> [UInt8] {
        var n = value
        var out = [UInt8]()
        while n >= 128 { out.append(UInt8(n & 127) | 128); n >>= 7 }
        out.append(UInt8(n))
        return out
    }

    mutating func putVarint(_ tag: UInt64, _ value: UInt32) {
        parts += HGProto.varint(tag << 3)
        parts += HGProto.varint(UInt64(value))
    }

    mutating func putBytes(_ tag: UInt64, _ bytes: [UInt8]) {
        parts += HGProto.varint((tag << 3) | 2)
        parts += HGProto.varint(UInt64(bytes.count))
        parts += bytes
    }

    mutating func putUtf8(_ tag: UInt64, _ value: String) {
        putBytes(tag, Array(value.utf8))
    }

    mutating func putProto(_ tag: UInt64, _ value: HGProto) {
        putBytes(tag, value.parts)
    }
}

// MARK: - Argus / Ladon（551 播放签名）

enum HGArgus {
    static let licenseID: UInt64 = 1611921764
    static let signKey: [UInt8] = hgHexBytes("fc78e0a9657a0c748ce51559903ccf03510e51d3cff232d71343e88a321c5304")
    static let aesKey: [UInt8] = hgHexBytes("d31e3718288a1027baab59f146a09a9c")
    static let aesIV: [UInt8] = hgHexBytes("ea180a0336ed352fcd24e4d50018ae54")
    static let magic8: [UInt8] = hgHexBytes("f2f7fcfff2f7fcff")
    static let tail9: [UInt8] = hgHexBytes("eafb2cfe8568519154")

    static func bodyHash(_ stubHex: String) -> [UInt8] {
        if stubHex.isEmpty { return Array(HGSM3.hash([UInt8](repeating: 0, count: 16))[0..<6]) }
        let isHex = stubHex.allSatisfy { $0.isHexDigit } && stubHex.count % 2 == 0
        let bytes: [UInt8] = isHex ? hgHexBytes(stubHex.lowercased()) : []
        return Array(HGSM3.hash(bytes)[0..<6])
    }

    static func queryHash(_ query: String) -> [UInt8] {
        let bytes = query.isEmpty ? [UInt8](repeating: 0, count: 16) : Array(query.utf8)
        return Array(HGSM3.hash(bytes)[0..<6])
    }

    static func sign(query: String, stubHex: String, ts: UInt64, aid: UInt64,
                     deviceId: String, installId: String, randField: UInt32) -> String {
        var inner15 = HGProto()
        inner15.putVarint(1, 1); inner15.putVarint(2, 1); inner15.putVarint(3, 1)
        inner15.putVarint(7, 0xc792eccc)
        var inner23 = HGProto()
        inner23.putUtf8(1, "NX551J"); inner23.putVarint(2, 8196); inner23.putVarint(4, 0x80e0d800)
        var bean = HGProto()
        bean.putVarint(1, 1077940818)
        bean.putVarint(2, 2)
        bean.putVarint(3, randField)
        bean.putUtf8(4, String(aid == 0 ? 1967 : aid))
        bean.putUtf8(5, deviceId)
        bean.putUtf8(6, String(licenseID))
        bean.putUtf8(7, hgQueryParam(query, "version_name") ?? "")
        bean.putUtf8(8, "v04.04.05-ov-android")
        bean.putVarint(9, 134744640)
        bean.putBytes(10, [UInt8](repeating: 0, count: 8))
        bean.putVarint(11, 0)
        bean.putVarint(12, UInt32(truncatingIfNeeded: ts << 1))
        bean.putBytes(13, bodyHash(stubHex))
        bean.putBytes(14, queryHash(query))
        bean.putProto(15, inner15)
        bean.putUtf8(16, installId)
        bean.putUtf8(20, "none")
        bean.putVarint(21, 738)
        bean.putProto(23, inner23)
        bean.putVarint(25, 2)
        let protobuf = HGAES128.pad16(bean.parts)
        var key = [UInt64]()
        for i in 0..<4 { key.append(hgReadLE64(signKey, i * 8)) }
        var framed = magic8
        for at in stride(from: 0, to: protobuf.count, by: 16) {
            let (x, y) = HGSimon.encrypt(hgReadLE64(protobuf, at), hgReadLE64(protobuf, at + 8), key: key)
            framed += hgLE64(x)
            framed += hgLE64(y)
        }
        framed += tail9
        for i in 8..<framed.count { framed[i] ^= magic8[i % 8] }
        let padded = HGAES128.pad16(framed.reversed() + Array("ao".utf8))
        let cipher = HGAES128.cbcEncrypt(padded, key: aesKey, iv: aesIV, pkcs7: false)
        return Data([0xf2, 0x81] + cipher).base64EncodedString()
    }
}

enum HGLadon {
    static func encrypt(ts: UInt64, licenseID: UInt64, aid: UInt64, random4: [UInt8]) -> String {
        let aidText = String(aid)
        let digest = HGMD5.hex(random4 + Array(aidText.utf8))
        let ascii = Array(digest.utf8)
        var words = [UInt64]()
        for i in 0..<4 { words.append(hgReadLE64(ascii, i * 8)) }
        var table: [UInt64] = [words[0]]
        var queue: [UInt64] = [words[2], words[3]]
        var b0 = words[0], b8 = words[1]
        for i in 0..<34 {
            var x8 = (hgRor64(b8, 8) &+ b0) ^ UInt64(i)
            queue.append(x8)
            x8 ^= hgRol64(b0, 3)
            table.append(x8)
            b0 = x8
            b8 = queue.removeFirst()
        }
        let input = HGAES128.pad16(Array("\(ts)-\(licenseID)-\(aidText)".utf8))
        var out = [UInt8](repeating: 0, count: input.count)
        for at in stride(from: 0, to: input.count, by: 16) {
            var a = hgReadLE64(input, at), b = hgReadLE64(input, at + 8)
            for i in 0..<34 {
                b = table[i] ^ (a &+ hgRor64(b, 8))
                a = b ^ hgRol64(a, 3)
            }
            hgWriteLE64(&out, at, a)
            hgWriteLE64(&out, at + 8, b)
        }
        return Data(random4 + out).base64EncodedString()
    }
}

/// 播放签名头（x-argus / x-ladon / x-khronos / x-ss-req-ticket；带 body 时补 x-ss-stub）
func hgSignPlayer(query: String, body: [UInt8]? = nil, ts: UInt64,
                  randField: UInt32, ladonRandom: [UInt8]) -> [String: String] {
    var aid: UInt64 = 1967
    if let text = hgQueryParam(query, "aid"), let v = UInt64(text) { aid = v }
    let stub = (body?.isEmpty == false) ? HGMD5.hex(body!) : ""
    var headers: [String: String] = [
        "x-ss-req-ticket": String(ts * 1000),
        "x-khronos": String(ts),
        "x-ladon": HGLadon.encrypt(ts: ts, licenseID: HGArgus.licenseID, aid: aid, random4: ladonRandom),
        "x-argus": HGArgus.sign(query: query, stubHex: stub, ts: ts, aid: aid,
                                deviceId: hgQueryParam(query, "device_id") ?? "", installId: "", randField: randField),
    ]
    if !stub.isEmpty { headers["x-ss-stub"] = stub }
    return headers
}

// MARK: - ttEncrypt（匿名设备注册载荷）

enum HGttEncrypt {
    static let kdfSalt: [UInt8] = hgHexBytes("4dd4c2e6b83162090e52b3c7a6733ba41cb2462b829ab58a196b39db57177524f49baf7f08e8d68d26a72e37c1a95a2f1f05a51892aef2949732b62a38aadd58")

    static func encrypt(payload: [UInt8], random32: [UInt8]) -> [UInt8] {
        let compressed = hgGzipStored(payload)
        let derived = HGSHA512.hash(HGSHA512.hash(random32) + kdfSalt)
        let plaintext = HGSHA512.hash(compressed) + compressed
        let cipher = HGAES128.cbcEncrypt(plaintext, key: Array(derived[0..<16]), iv: Array(derived[16..<32]), pkcs7: true)
        return hgHexBytes("746305100000") + random32 + cipher
    }
}

/// gzip 容器 + deflate stored 块（BTYPE=00 不压缩也是合法 deflate ⇒ 不依赖 Compression/zlib，
/// 服务端 gunzip 照常解；注册载荷 ~1.5KB，不压缩也就大一点点）
func hgGzipStored(_ data: [UInt8]) -> [UInt8] {
    var out: [UInt8] = [0x1f, 0x8b, 0x08, 0x00, 0, 0, 0, 0, 0x00, 0x03]
    if data.isEmpty {
        out += [0x01, 0, 0, 0xff, 0xff]
    } else {
        var at = 0
        while at < data.count {
            let n = min(65535, data.count - at)
            let last = at + n >= data.count
            out.append(last ? 0x01 : 0x00)
            out.append(UInt8(n & 0xff)); out.append(UInt8(n >> 8))
            let inv = ~UInt16(n)
            out.append(UInt8(inv & 0xff)); out.append(UInt8(inv >> 8))
            out += data[at..<at+n]
            at += n
        }
    }
    let crc = hgCRC32(data)
    for i in 0..<4 { out.append(UInt8((crc >> (8 * UInt32(i))) & 0xff)) }
    let size = UInt32(truncatingIfNeeded: data.count)
    for i in 0..<4 { out.append(UInt8((size >> (8 * UInt32(i))) & 0xff)) }
    return out
}

func hgCRC32(_ data: [UInt8]) -> UInt32 {
    var crc: UInt32 = 0xffffffff
    for byte in data {
        crc ^= UInt32(byte)
        for _ in 0..<8 { crc = (crc >> 1) ^ ((crc & 1) != 0 ? 0xedb88320 : 0) }
    }
    return crc ^ 0xffffffff
}

// MARK: - spade（内容密钥推导 / URL 解密）

/// spade_a → 16 字节 CENC 密钥（参考 deriveContentKey：位移 + 异或 + popcount 还原 hex）
func hgDeriveContentKey(_ spadeA: String) -> [UInt8]? {
    let normalized = spadeA.trimmingCharacters(in: .whitespacesAndNewlines)
        .replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
    guard let rawData = Data(base64Encoded: normalized.padding(toLength: ((normalized.count + 3) / 4) * 4, withPad: "=", startingAt: 0)) else { return nil }
    let raw = [UInt8](rawData)
    guard raw.count >= 3 else { return nil }
    var v8 = raw.count - Int(raw[0] ^ raw[1] ^ raw[2]) + 47
    v8 = min(v8, raw.count - 1)
    guard v8 >= 33 else { return nil }
    var work = Array(raw[1..<1+v8])
    var a: UInt8 = 85, b: UInt8 = 246
    for i in 0..<v8 {
        let old = work[i]
        let previous = (i & 1) != 0 ? a : b
        if (i & 1) != 0 { a = old } else { b = old }
        let pop = UInt8(i.nonzeroBitCount)
        work[i] = UInt8(bitPattern: Int8(truncatingIfNeeded: -21 - Int(pop) + Int(previous ^ old)))
    }
    let hex = String(decoding: work[1..<33], as: UTF8.self)
    guard hex.count == 32, hex.allSatisfy({ $0.isHexDigit }) else { return nil }
    return hgHexBytes(hex.lowercased())
}

/// key_seed 场景的播放地址解密（参考 decryptSpadeUrl：头部 a8..01 00 + AES-CBC + 去零尾）
func hgDecryptSpadeURL(_ encoded: String, seed: [UInt8]) -> String? {
    guard let rawData = Data(base64Encoded: encoded.trimmingCharacters(in: .whitespacesAndNewlines)),
          rawData.count >= 5 else { return nil }
    let raw = [UInt8](rawData)
    guard raw[0] == 0xa8, raw[2] == 0x01, raw[3] == 0x00 else { return nil }
    let cipherLength = ((raw.count - 4) / 16) * 16
    guard cipherLength > 0 else { return nil }
    let h1 = HGSHA512.hash(seed)
    let h2 = HGSHA512.hash(h1 + HGttEncrypt.kdfSalt)
    var plaintext = HGAES128.cbcDecrypt(Array(raw[4..<4+cipherLength]), key: Array(h2[0..<16]), iv: Array(h2[16..<32]))
    if let padding = plaintext.last, padding >= 1, padding <= 16, Int(padding) <= plaintext.count {
        plaintext.removeLast(Int(padding))
    }
    while plaintext.last == 0 { plaintext.removeLast() }
    return String(decoding: plaintext, as: UTF8.self)
}

// MARK: - 小工具

func hgHexBytes(_ hex: String) -> [UInt8] {
    var out = [UInt8]()
    var index = hex.startIndex
    while index < hex.endIndex {
        let next = hex.index(index, offsetBy: 2, limitedBy: hex.endIndex) ?? hex.endIndex
        if next > index, let v = UInt8(hex[index..<next], radix: 16) { out.append(v) }
        index = next
    }
    return out
}

func hgReadLE64(_ bytes: [UInt8], _ at: Int) -> UInt64 {
    var v: UInt64 = 0
    for i in (0..<8).reversed() { v = (v << 8) | UInt64(bytes[at + i]) }
    return v
}

func hgLE64(_ value: UInt64) -> [UInt8] {
    (0..<8).map { UInt8((value >> (8 * UInt64($0))) & 0xff) }
}

func hgWriteLE64(_ bytes: inout [UInt8], _ at: Int, _ value: UInt64) {
    for i in 0..<8 { bytes[at + i] = UInt8((value >> (8 * UInt64(i))) & 0xff) }
}

/// 取 query 里某个参数的解码值（+ 当空格；签名对 query 字节级敏感 ⇒ 与参考一致）
func hgQueryParam(_ query: String, _ name: String) -> String? {
    for part in query.split(separator: "&", omittingEmptySubsequences: false) {
        let pair = part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        let key = String(pair[0]).replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? String(pair[0])
        if key == name {
            let raw = pair.count > 1 ? String(pair[1]) : ""
            return raw.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? raw
        }
    }
    return nil
}

/// python urllib.quote 语义的 query 编码：encodeURIComponent 不转 !'()*，
/// 参考实现再把 !'() 补转（大写 %XX）⇒ 最终只有 A-Za-z0-9 -_.~* 不转
func hgPythonURLEncode(_ pairs: [(String, String)]) -> String {
    let safe = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.~*".utf8)
    func encode(_ text: String) -> String {
        var out = ""
        for byte in text.utf8 {
            if safe.contains(byte) {
                out.append(Character(UnicodeScalar(byte)))
            } else {
                out += String(format: "%%%02X", byte)
            }
        }
        return out
    }
    return pairs.map { encode($0.0) + "=" + encode($0.1) }.joined(separator: "&")
}