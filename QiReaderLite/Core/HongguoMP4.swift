import Foundation

/// ⭐⭐⭐ **红果 CENC-MP4 整集解密**（zfdang/hongguo-open-player hongguo.js decryptMp4Buffer 移植）⭐⭐⭐
///
/// App 通道返回的 mp4 是 cenc-aes-ctr 整样本加密：stsd 里是 encv/enca + sinf，
/// senc 给每样本 8 字节 nonce。AVPlayer 不认这种文件 ⇒ 下载整集（一集 ≤ 8MB）后：
///   ① 每样本 AES-128-CTR 解密（nonce8 + 零计数器）
///   ② 重建 moov：剥 senc/saio/saiz/sgpd/sbgp，encv/enca 按 frma/avcC/hvcC 还原
///      avc1/hvc1/mp4a，stco/co64 偏移按新布局改写，moov 挪到 mdat 前（faststart）
/// 输出写临时文件给 AVPlayer 播（文件级播放，不用自定义 resource loader）。
/// 只依赖 Foundation ⇒ Linux swiftc 可对拍 Node 参考输出（逐字节一致）。

enum HGMP4Error: Error {
    case invalidBox(String)
    case unsupported(String)
    case invalidKey
}

struct HGMP4Box {
    let typ: String
    let off: Int
    let size: Int
    let hdr: Int
    var children: [HGMP4Box]?
}

enum HGMP4 {
    static let containerTypes: Set<String> = ["moov", "trak", "mdia", "minf", "stbl", "edts", "dinf", "udta"]
    static let auxTypes: Set<String> = ["senc", "saio", "saiz", "sgpd", "sbgp"]

    static func be32(_ d: [UInt8], _ at: Int) -> Int {
        Int(UInt32(d[at]) << 24 | UInt32(d[at+1]) << 16 | UInt32(d[at+2]) << 8 | UInt32(d[at+3]))
    }

    static func writeBE32(_ d: inout [UInt8], _ at: Int, _ v: Int) {
        let u = UInt32(truncatingIfNeeded: v)
        d[at] = UInt8(u >> 24); d[at+1] = UInt8((u >> 16) & 0xff); d[at+2] = UInt8((u >> 8) & 0xff); d[at+3] = UInt8(u & 0xff)
    }

    static func be64(_ d: [UInt8], _ at: Int) -> Int {
        var v: UInt64 = 0
        for i in 0..<8 { v = (v << 8) | UInt64(d[at + i]) }
        return Int(v)
    }

    static func writeBE64(_ d: inout [UInt8], _ at: Int, _ v: Int) {
        let u = UInt64(truncatingIfNeeded: v)
        for i in 0..<8 { d[at + i] = UInt8((u >> (8 * UInt64(7 - i))) & 0xff) }
    }

    static func type(_ d: [UInt8], _ at: Int) -> String {
        String(decoding: d[at..<at+4], as: UTF8.self)
    }

    static func parseBoxes(_ d: [UInt8], _ start: Int, _ end: Int, depth: Int = 0) throws -> [HGMP4Box] {
        guard depth <= 32 else { throw HGMP4Error.invalidBox("MP4 box nesting exceeds limit") }
        var boxes = [HGMP4Box]()
        var off = start
        while off + 8 <= end {
            var size = be32(d, off)
            let typ = type(d, off + 4)
            var hdr = 8
            if size == 1 {
                guard off + 16 <= end else { throw HGMP4Error.invalidBox("Truncated MP4 box header") }
                size = be64(d, off + 8)
                hdr = 16
            } else if size == 0 {
                size = end - off
            }
            guard size >= hdr, off + size <= end else { throw HGMP4Error.invalidBox("Invalid MP4 box size") }
            var children: [HGMP4Box]?
            if containerTypes.contains(typ) {
                children = try parseBoxes(d, off + hdr, off + size, depth: depth + 1)
            }
            boxes.append(HGMP4Box(typ: typ, off: off, size: size, hdr: hdr, children: children))
            off += size
        }
        guard off == end else { throw HGMP4Error.invalidBox("Truncated MP4 box") }
        return boxes
    }

    struct Track {
        var sizes: [Int]
        var offs: [Int]
        var ivs: [[UInt8]]
        var encrypted: Bool
    }

    /// 每轨样本表 + CENC IV（参考 mp4TrackInfo；只支持整样本加密 + 8 字节 IV 的布局）
    static func trackInfo(_ d: [UInt8], _ top: [HGMP4Box]) throws -> [Track] {
        if top.contains(where: { $0.typ == "moof" }) {
            throw HGMP4Error.unsupported("Fragmented MP4 is not supported")
        }
        func walk(_ boxes: [HGMP4Box]) -> [HGMP4Box] {
            var out = [HGMP4Box]()
            for b in boxes {
                if let c = b.children { out += walk(c) }
                out.append(b)
            }
            return out
        }
        let stbls = walk(top).filter { $0.typ == "stbl" }
        var tracks = [Track]()
        var sampleBudget = 0
        for stbl in stbls {
            let kids = stbl.children ?? []
            func get(_ t: String) -> HGMP4Box? { kids.first { $0.typ == t } }
            guard let stsz = get("stsz"), let stco = get("stco") ?? get("co64"), let stsc = get("stsc") else { continue }
            let senc = get("senc")
            var encrypted = false
            if let stsd = get("stsd") {
                var cursor = stsd.off + 16
                let count = be32(d, stsd.off + 12)
                for _ in 0..<count {
                    guard cursor + 8 <= stsd.off + stsd.size else { throw HGMP4Error.invalidBox("Truncated MP4 sample description") }
                    let size = be32(d, cursor)
                    guard size >= 8, cursor + size <= stsd.off + stsd.size else { throw HGMP4Error.invalidBox("Invalid MP4 sample description") }
                    let t = type(d, cursor + 4)
                    if t == "encv" || t == "enca" { encrypted = true }
                    cursor += size
                }
            }
            if encrypted && senc == nil { throw HGMP4Error.unsupported("Unsupported encrypted MP4 track layout") }

            let ss = be32(d, stsz.off + 12)
            let n = be32(d, stsz.off + 16)
            sampleBudget += n
            guard sampleBudget <= 100000, n <= 100000 else { throw HGMP4Error.invalidBox("MP4 sample count exceeds budget") }
            guard ss != 0 || 20 + n * 4 <= stsz.size else { throw HGMP4Error.invalidBox("Invalid MP4 sample sizes") }
            var sizes = [Int]()
            if ss == 0 {
                for i in 0..<n { sizes.append(be32(d, stsz.off + 20 + i * 4)) }
            } else {
                sizes = [Int](repeating: ss, count: n)
            }

            let nc = be32(d, stco.off + 12)
            let stride = stco.typ == "co64" ? 8 : 4
            guard 16 + nc * stride <= stco.size else { throw HGMP4Error.invalidBox("Invalid MP4 chunk offsets") }
            var chunkOffs = [Int]()
            for i in 0..<nc {
                let p = stco.off + 16 + i * stride
                chunkOffs.append(stride == 8 ? be64(d, p) : be32(d, p))
            }

            let ns = be32(d, stsc.off + 12)
            guard 16 + ns * 12 <= stsc.size else { throw HGMP4Error.invalidBox("Invalid MP4 sample-to-chunk table") }
            var stscTab = [(Int, Int, Int)]()
            for i in 0..<ns {
                stscTab.append((be32(d, stsc.off + 16 + i * 12), be32(d, stsc.off + 20 + i * 12), be32(d, stsc.off + 24 + i * 12)))
            }

            var ivs = [[UInt8]]()
            if let senc = senc {
                let sc = be32(d, senc.off + 12)
                guard be32(d, senc.off + 8) == 0, sc == n, senc.size == 16 + sc * 8 else {
                    throw HGMP4Error.unsupported("Unsupported CENC encryption layout (requires full samples and 8-byte IVs)")
                }
                for i in 0..<sc { ivs.append(Array(d[senc.off + 16 + i * 8..<senc.off + 24 + i * 8])) }
            } else if kids.contains(where: { $0.typ == "saio" || $0.typ == "saiz" }) {
                throw HGMP4Error.unsupported("Unsupported external CENC auxiliary data")
            }

            guard n == 0 || (!stscTab.isEmpty && stscTab[0].0 == 1) else { throw HGMP4Error.invalidBox("Invalid first MP4 chunk") }
            for (i, row) in stscTab.enumerated() {
                guard row.0 >= 1, row.0 <= nc, row.1 >= 1, row.1 <= n,
                      i == 0 || row.0 > stscTab[i-1].0 else {
                    throw HGMP4Error.invalidBox("Invalid MP4 chunk mapping")
                }
            }
            var chunkSpc = [Int: Int]()
            for (i, row) in stscTab.enumerated() {
                let next = i + 1 < stscTab.count ? stscTab[i+1].0 : nc + 1
                for ci in (row.0 - 1)..<(next - 1) { chunkSpc[ci] = row.1 }
            }
            var sampleOffs = [Int]()
            var si = 0
            for ci in 0..<nc {
                var off = chunkOffs[ci]
                let spc = chunkSpc[ci] ?? 1
                for _ in 0..<spc {
                    if si >= n { break }
                    sampleOffs.append(off)
                    off += sizes[si]
                    si += 1
                }
            }
            guard si == n else { throw HGMP4Error.invalidBox("MP4 sample-to-chunk count mismatch") }
            tracks.append(Track(sizes: sizes, offs: sampleOffs, ivs: ivs, encrypted: encrypted))
        }
        return tracks
    }

    /// 重建 moov：剥辅助 box、还原原始编码、按新布局改 chunk 偏移（参考 rebuildMoov）
    static func rebuildMoov(_ d: inout [UInt8], top: [HGMP4Box], order: [HGMP4Box]) throws -> [UInt8] {
        guard let moovBox = top.first(where: { $0.typ == "moov" }) else {
            throw HGMP4Error.invalidBox("no moov box")
        }
        func prune(_ box: HGMP4Box) -> HGMP4Box {
            var b = box
            if let kids = b.children {
                b.children = kids.filter { !auxTypes.contains($0.typ) }.map(prune)
            }
            return b
        }
        let tree = prune(moovBox)
        func walk(_ box: HGMP4Box) -> [HGMP4Box] {
            var out = [HGMP4Box]()
            for c in box.children ?? [] {
                out.append(c)
                out += walk(c)
            }
            return out
        }
        let all = walk(tree)

        // stsd：encv/enca → 原始编码（frma 或 avcC/hvcC 推断），sinf 剥掉
        var patches = [Int: [UInt8]]()
        for b in all where b.typ == "stsd" {
            let content = b.off + 8
            let count = be32(d, content + 4)
            var p = content + 8
            var entries = [[UInt8]]()
            for _ in 0..<count {
                let esize = be32(d, p)
                let etyp = type(d, p + 4)
                if etyp == "encv" || etyp == "enca" {
                    let hdrSize = etyp == "encv" ? 78 : 28
                    let children = try parseBoxes(d, p + 8 + hdrSize, p + esize)
                    let sinf = children.first { $0.typ == "sinf" }
                    var frmaType: String?
                    if let sinf = sinf {
                        let sinfKids = try parseBoxes(d, sinf.off + sinf.hdr, sinf.off + sinf.size)
                        if let frma = sinfKids.first(where: { $0.typ == "frma" }), frma.size == frma.hdr + 4 {
                            frmaType = type(d, frma.off + frma.hdr)
                        }
                    }
                    let newType: String?
                    if etyp == "enca" {
                        guard Int(d[p+16]) << 8 | Int(d[p+17]) == 0 else {
                            throw HGMP4Error.unsupported("Unsupported audio sample entry version")
                        }
                        newType = frmaType
                        guard let t = newType, ["mp4a", "ac-3", "ec-3", "Opus", "fLaC"].contains(t) else {
                            throw HGMP4Error.unsupported("Unsupported protected audio codec")
                        }
                    } else {
                        let avc = children.contains { $0.typ == "avcC" }
                        let hevc = children.contains { $0.typ == "hvcC" }
                        newType = frmaType ?? (avc && !hevc ? "avc1" : hevc && !avc ? "hvc1" : nil)
                        guard let t = newType, ["avc1", "avc3", "hvc1", "hev1"].contains(t),
                              t.hasPrefix("avc") ? (avc && !hevc) : (hevc && !avc) else {
                            throw HGMP4Error.unsupported("无法确定加密视频的原始编码，请更换片源重试")
                        }
                    }
                    var entry = [UInt8](repeating: 0, count: 8 + hdrSize)
                    entry.replaceSubrange(4..<8, with: Array((newType ?? "").utf8))
                    entry.replaceSubrange(8..<8+hdrSize, with: d[p+8..<p+8+hdrSize])
                    var full = entry
                    for child in children where child.typ != "sinf" {
                        full += d[child.off..<child.off+child.size]
                    }
                    writeBE32(&full, 0, full.count)
                    entries.append(full)
                } else {
                    entries.append(Array(d[p..<p+esize]))
                }
                p += esize
            }
            var stsdHdr = Array(d[b.off..<content+8])
            writeBE32(&stsdHdr, 12, entries.count)
            var fullStsd = stsdHdr + entries.flatMap { $0 }
            writeBE32(&fullStsd, 0, fullStsd.count)
            patches[b.off] = fullStsd
        }

        func serialize(_ box: HGMP4Box) -> [UInt8] {
            guard let kids = box.children else {
                return patches[box.off] ?? Array(d[box.off..<box.off+box.size])
            }
            let body = kids.flatMap(serialize)
            var hdrb = Array(d[box.off..<box.off+box.hdr])
            if box.hdr == 8 {
                writeBE32(&hdrb, 0, 8 + body.count)
            } else {
                writeBE32(&hdrb, 0, 1)
                writeBE64(&hdrb, 8, 16 + body.count)
            }
            return hdrb + body
        }

        let first = serialize(tree)
        // 新布局里每个顶层 box 的目的地（moov 用重建后的长度）
        var destinations = [Int: Int]()
        var destination = 0
        for box in order {
            destinations[box.off] = destination
            destination += box.typ == "moov" ? first.count : box.size
        }
        for b in all where b.typ == "stco" || b.typ == "co64" {
            let count = be32(d, b.off + b.hdr + 4)
            let stride = b.typ == "co64" ? 8 : 4
            guard b.hdr + 8 + count * stride <= b.size else { throw HGMP4Error.invalidBox("Invalid MP4 chunk table") }
            for i in 0..<count {
                let position = b.off + b.hdr + 8 + i * stride
                let old = stride == 8 ? be64(d, position) : be32(d, position)
                guard let source = top.first(where: { old >= $0.off && old < $0.off + $0.size }),
                      let dest = destinations[source.off] else {
                    throw HGMP4Error.invalidBox("Invalid MP4 chunk offset")
                }
                let updated = old + dest - source.off
                if stride == 8 { writeBE64(&d, position, updated) } else { writeBE32(&d, position, updated) }
            }
        }
        // stco 改写发生在 d 上 ⇒ 再序列化一次才能带上（参考实现同序）
        return serialize(tree)
    }

    /// 整集解密：输入加密 MP4 + 16 字节密钥，输出可直接给 AVPlayer 的 MP4
    static func decrypt(_ input: Data, key: [UInt8]) throws -> Data {
        var d = [UInt8](input)
        let total = d.count
        let top = try parseBoxes(d, 0, total)
        guard let moov = top.first(where: { $0.typ == "moov" }) else {
            throw HGMP4Error.invalidBox("no moov box found in MP4")
        }
        let tracks = try trackInfo(d, top)
        let hasEncryption = tracks.contains { $0.encrypted || !$0.ivs.isEmpty }
        if hasEncryption && key.count != 16 { throw HGMP4Error.invalidKey }
        for track in tracks {
            for (i, off) in track.offs.enumerated() {
                let sz = track.sizes[i]
                guard off + sz <= total else { throw HGMP4Error.invalidBox("MP4 sample exceeds file bounds") }
                if i < track.ivs.count {
                    var iv = [UInt8](repeating: 0, count: 16)
                    iv.replaceSubrange(0..<8, with: track.ivs[i][0..<8])
                    let plain = HGAES128.ctrCrypt(Array(d[off..<off+sz]), key: key, iv: iv)
                    d.replaceSubrange(off..<off+sz, with: plain)
                }
            }
        }
        var order = top
        if let firstMedia = order.firstIndex(where: { $0.typ == "mdat" }),
           let moovIdx = order.firstIndex(where: { $0.typ == "moov" }), moovIdx > firstMedia {
            order.remove(at: moovIdx)
            order.insert(moov, at: firstMedia)
        }
        let newMoov = try rebuildMoov(&d, top: top, order: order)
        var out = [UInt8]()
        out.reserveCapacity(total)
        for box in order {
            out += box.typ == "moov" ? newMoov : Array(d[box.off..<box.off+box.size])
        }
        return Data(out)
    }
}