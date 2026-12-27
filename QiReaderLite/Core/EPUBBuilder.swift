import Foundation

// ⭐⭐⭐ EPUB 导出（build 1046 · 2026-12-27「全做」清单 P4 第 5 项）⭐⭐⭐
//
// 自写一个极小的 ZIP 写入器（只存储、不压缩） + EPUB 3 结构：
//   mimetype / META-INF/container.xml / OEBPS/content.opf / OEBPS/nav.xhtml / OEBPS/chN.xhtml
// ⇒ 导出后可以分享到「图书」/阅读 App；或者发到 Kindle 的推送邮箱（Kindle 收 EPUB 需先转）
//
// 纯 Foundation ⇒ 沙盒能真编真测（CRC32 有标准向量、“123456789” = CBF43926）

enum EPUBBuilder {
    struct Chapter {
        let title: String
        let text: String
    }

    static func escapeXML(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for ch in s {
            switch ch {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&#39;"
            default: out.append(ch)
            }
        }
        return out
    }

    // MARK: - CRC32（ZIP 要）

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for b in data {
            var c = (crc ^ UInt32(b)) & 0xFF
            for _ in 0..<8 {
                c = (c & 1) != 0 ? (0xEDB8_8320 ^ (c >> 1)) : (c >> 1)
            }
            crc = (crc >> 8) ^ c
        }
        return crc ^ 0xFFFF_FFFF
    }

    // MARK: - 正文 → XHTML

    static func paragraphs(_ text: String) -> [String] {
        text.split(whereSeparator: { $0 == "\n" || $0 == "\r" })
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    static func chapterXHTML(title: String, text: String) -> String {
        var body = ""
        for p in paragraphs(text) {
            body += "<p>" + escapeXML(p) + "</p>\n"
        }
        return "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n<!DOCTYPE html>\n"
            + "<html xmlns=\"http://www.w3.org/1999/xhtml\" xml:lang=\"zh\"><head><meta charset=\"utf-8\"/>"
            + "<title>" + escapeXML(title) + "</title></head><body>"
            + "<h2>" + escapeXML(title) + "</h2>\n" + body + "</body></html>"
    }

    // MARK: - 最小 ZIP（存储法）

    private static func u16(_ v: UInt16) -> [UInt8] { [UInt8(v & 0xff), UInt8((v >> 8) & 0xff)] }
    private static func u32(_ v: UInt32) -> [UInt8] {
        [UInt8(v & 0xff), UInt8((v >> 8) & 0xff), UInt8((v >> 16) & 0xff), UInt8((v >> 24) & 0xff)]
    }

    static func zip(entries: [(name: String, data: Data)]) -> Data {
        var out: [UInt8] = []
        var central: [UInt8] = []
        let dosTime: UInt16 = 0
        let dosDate: UInt16 = 0x0021   // 1980-01-01
        for e in entries {
            let nameBytes = Array(e.name.utf8)
            let crc = crc32(e.data)
            let offset = UInt32(out.count)
            let size = UInt32(e.data.count)
            out += [0x50, 0x4b, 0x03, 0x04]
            out += u16(20)          // version needed
            out += u16(0x0800)      // UTF-8 names
            out += u16(0)           // method: store
            out += u16(dosTime); out += u16(dosDate)
            out += u32(crc); out += u32(size); out += u32(size)
            out += u16(UInt16(nameBytes.count)); out += u16(0)
            out += nameBytes
            out += Array(e.data)

            central += [0x50, 0x4b, 0x01, 0x02]
            central += u16(20); central += u16(20)
            central += u16(0x0800); central += u16(0)
            central += u16(dosTime); central += u16(dosDate)
            central += u32(crc); central += u32(size); central += u32(size)
            central += u16(UInt16(nameBytes.count))
            central += u16(0); central += u16(0)   // extra / comment
            central += u16(0); central += u16(0)   // disk / internal attr
            central += u32(0)                       // external attr
            central += u32(offset)
            central += nameBytes
        }
        let cdOffset = UInt32(out.count)
        out += central
        out += [0x50, 0x4b, 0x05, 0x06]
        out += u16(0); out += u16(0)
        out += u16(UInt16(entries.count)); out += u16(UInt16(entries.count))
        out += u32(UInt32(central.count)); out += u32(cdOffset)
        out += u16(0)
        return Data(out)
    }

    // MARK: - 组书

    static func build(title: String, author: String, chapters: [Chapter],
                      identifier: String = "urn:qireaderlite:book", modified: String = "2026-01-01T00:00:00Z") -> Data {
        let bookTitle = title.isEmpty ? "未命名" : title
        var entries: [(name: String, data: Data)] = []
        entries.append((name: "mimetype", data: Data("application/epub+zip".utf8)))
        entries.append((name: "META-INF/container.xml", data: Data("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\"><rootfiles><rootfile full-path=\"OEBPS/content.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles></container>".utf8)))

        var manifest = ""
        var spine = ""
        var navItems = ""
        for (i, ch) in chapters.enumerated() {
            let id = "ch" + String(i + 1)
            let name = "ch" + String(i + 1) + ".xhtml"
            manifest += "<item id=\"" + id + "\" href=\"" + name + "\" media-type=\"application/xhtml+xml\"/>\n"
            spine += "<itemref idref=\"" + id + "\"/>\n"
            navItems += "<li><a href=\"" + name + "\">" + escapeXML(ch.title) + "</a></li>\n"
            entries.append((name: "OEBPS/" + name, data: Data(chapterXHTML(title: ch.title, text: ch.text).utf8)))
        }
        manifest += "<item id=\"nav\" href=\"nav.xhtml\" media-type=\"application/xhtml+xml\" properties=\"nav\"/>\n"
        let nav = "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n<!DOCTYPE html>\n"
            + "<html xmlns=\"http://www.w3.org/1999/xhtml\" xmlns:epub=\"http://www.idpf.org/2007/ops\" xml:lang=\"zh\"><head><meta charset=\"utf-8\"/><title>目录</title></head>"
            + "<body><nav epub:type=\"toc\" id=\"toc\"><h1>目录</h1><ol>\n" + navItems + "</ol></nav></body></html>"
        entries.append((name: "OEBPS/nav.xhtml", data: Data(nav.utf8)))

        let opf = "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n"
            + "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" unique-identifier=\"bookid\" xml:lang=\"zh\">"
            + "<metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">"
            + "<dc:identifier id=\"bookid\">" + escapeXML(identifier) + "</dc:identifier>"
            + "<dc:title>" + escapeXML(bookTitle) + "</dc:title>"
            + "<dc:creator>" + escapeXML(author) + "</dc:creator>"
            + "<dc:language>zh</dc:language>"
            + "<meta property=\"dcterms:modified\">" + modified + "</meta>"
            + "</metadata><manifest>\n" + manifest + "</manifest><spine>\n" + spine + "</spine></package>"
        entries.append((name: "OEBPS/content.opf", data: Data(opf.utf8)))
        return zip(entries: entries)
    }
}
