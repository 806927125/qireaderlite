import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// ⭐⭐⭐ **红果 App 播放通道**（zfdang/hongguo-open-player 的 playback-device + app-source 移植）⭐⭐⭐
///
/// 为什么换：openhongguo SDK 0.4.1 播放接口对匿名设备一律空响应（ANONYMOUS_LIMITED，
/// 2026-12-19 沙盒 CLI 实测，自动换 2 台设备也救不回）⇒ 目录/分集仍走 SDK，
/// **播放**改走 App 通道：
///   ① ttEncrypt 匿名设备注册（log5-applog-lf.fqnovel.com，免登录，档案存 UserDefaults）
///   ② video_tab GET 取址（551 Argus/Ladon 签名；三个线路轮试）
///   ③ 全线路空响应 = 当前设备被风控 ⇒ 换新设备再试一轮（zfdang 同款对策）
///   ④ 选流：H.264 优先、HEVC(bytevc1/hvc1) 次之；bytevc2 iOS 解不了 ⇒ 明确提示
///   ⑤ cenc-aes-ctr 整集下载后本地解密（HongguoMP4）⇒ AVPlayer 播文件
///
/// ⚠️ 一集只有几 MB（80 秒短剧），整集下载 + 解密 < 1s（沙盒实测 0.6s）⇒ 不做流式代理。
///
/// ⭐⭐⭐ **2026-12-26 修复「播放通道暂时受限」**（真机 + 沙盒实测）：
///   多集版 3 条 video_tab 线路（tabAPIs）全返回 200 空响应（换新设备 / 保底设备也一样）
///   ⇒ 红果已把匿名取址切到**单集版** `video_tab/video_model/v1/`（GET、player 签名、74332 参数，
///     need_all_video_definition=true / need_mp4_align=false / use_os_player=false）
///   ⇒ 响应 data.video_model（JSON 字符串）里 video_list 有 bytevc2 360p~720p + **bytevc1 1080p**
///     （HEVC 可播），encrypt_info.spade_a 走原 CENC 解密链路
///   ⇒ 现在**先打单集版**，空才退回多集版 3 条线路（原重试阶梯 / 换设备 / 保底全保留）

struct HGPlaybackStream {
    let url: String
    let backups: [String]
    /// 32 位 hex 的 16 字节 CENC 密钥；nil = 未加密
    let contentKeyHex: String?
    let codec: String
    let quality: String
}

enum HGPlaybackError: Error {
    case registration
    /// 带诊断串：注册/各线路/换设备/保底 的逐段结果，便于真机定位风控形态
    case emptyResponse(String)
    case unsupportedCodec
    case invalidResponse
    case network

    var message: String {
        switch self {
        case .registration: return "播放设备注册失败，请稍后重试"
        case .emptyResponse(let diag): return "播放通道暂时受限，请稍后重试（\(diag)）"
        case .unsupportedCodec: return "本集使用 ByteVC2 编码，暂不支持播放"
        case .invalidResponse: return "播放地址解析失败，请重试"
        case .network: return "网络不给力，检查网络后重试"
        }
    }
}

struct HGDevice {
    let deviceId: String
    let installId: String
    let cdid: String
    let cookie: String
}

actor HongguoAppSource {
    static let shared = HongguoAppSource()

    static let registerURL = "https://log5-applog-lf.fqnovel.com/service/2/device_register/?tt_data=a&cronet_version=8d40f833_2026-03-03&ttnet_version=4.2.243.31-douyin&use_store_region_cookie=1"
    static let tabAPIs = [
        "https://api5-normal-sinfonlineb.fqnovel.com/reading/bookapi/video_tab/multi_video_model/v1/",
        "https://api5-normal-hl.fqnovel.com/reading/bookapi/video_tab/multi_video_model/v1/",
        "https://api5-normal-lf.fqnovel.com/reading/bookapi/video_tab/multi_video_model/v1/",
    ]
    /// ⭐⭐⭐ 2026-12-26：单集版 video_tab（红果新版端点；多集版 3 条线路已全空 ⇒ 先打这里）
    static let singleTabAPI = "https://api5-normal-sinfonlinea.fqnovel.com/reading/bookapi/video_tab/video_model/v1/"
    static let videoUA = "com.phoenix.read/71332 (Linux; U; Android 16; zh_CN; 25053RT47C; Build/BP2A.250605.031.A3; Cronet/TTNetVersion:04657795 2026-01-23 QuicVersion:c67e9834 2025-09-08)"
    static let playbackUA = "com.phoenix.read/74332 (Linux; U; Android 16; zh_CN; 25053RT47C; Build/BP2A.250605.031.A3; Cronet/TTNetVersion:04657795 2026-01-23 QuicVersion:c67e9834 2025-09-08)"
    /// 片源 CDN 白名单（参考 checkedUrl：只认 https + 这几个域）
    static let mediaDomains = ["qznovelvod.com", "fqnovelvod.com", "douyinvod.com"]

    /// 基准保底设备（zfdang DEFAULT_VERIFIED_DEVICE 同款）：新注册设备被风控时的长寿命匿名设备
    static let benchDevice = HGDevice(deviceId: "1624456208323876", installId: "1624456208327972",
                                      cdid: "91d56f7e-c027-4ce9-9a3c-229d59a13c3b",
                                      cookie: "install_id=1624456208327972; store-region=cn-bj; store-region-src=did")
    /// 新设备跨集群同步窗口 / 同步重试延迟 / 风控冷却 / 换设备最小间隔（zfdang 同款常量）
    static let freshSyncWindow: TimeInterval = 15
    static let freshRetryDelay: UInt64 = 1_500_000_000
    static let cooldownSeconds: TimeInterval = 60
    static let rotateMinInterval: TimeInterval = 30

    private var device: HGDevice?
    /// deviceId → 注册时刻（判新设备同步窗口）；deviceId → 冷却截止（全空后 60s 内不重复撞）
    private var bornAt = [String: Date]()
    private var cooldownUntil = [String: Date]()
    private var lastRotate = Date.distantPast
    /// 本次 resolve 的逐段诊断
    private var trace = [String]()
    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        // iOS 上 URLSession 默认会用 cookie 存储覆盖手工 Cookie 头 ⇒ 关掉，保证 install_id 原样发出
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    // MARK: 设备

    private func loadDevice() -> HGDevice? {
        let d = UserDefaults.standard
        guard let id = d.string(forKey: "hg.play.device_id"), !id.isEmpty,
              let iid = d.string(forKey: "hg.play.iid"), !iid.isEmpty,
              let cdid = d.string(forKey: "hg.play.cdid"),
              let cookie = d.string(forKey: "hg.play.cookie") else { return nil }
        return HGDevice(deviceId: id, installId: iid, cdid: cdid, cookie: cookie)
    }

    private func saveDevice(_ dev: HGDevice) {
        let d = UserDefaults.standard
        d.set(dev.deviceId, forKey: "hg.play.device_id")
        d.set(dev.installId, forKey: "hg.play.iid")
        d.set(dev.cdid, forKey: "hg.play.cdid")
        d.set(dev.cookie, forKey: "hg.play.cookie")
        device = dev
    }

    private func ensureDevice() async throws -> HGDevice {
        if let dev = device { return dev }
        if let dev = loadDevice() { device = dev; return dev }
        return try await registerDevice()
    }

    /// 匿名设备注册（ttEncrypt 载荷；device_id/install_id 从响应拿，cookie 兜底 install_id）
    private func registerDevice() async throws -> HGDevice {
        let now = Int(Date().timeIntervalSince1970 * 1000)
        let cdid = UUID().uuidString.lowercased()
        let header: [String: Any] = [
            "display_name": "红果免费短剧", "update_version_code": 74332, "manifest_version_code": 74332,
            "app_version_minor": "7.4.3.32", "aid": 8662, "channel": "update_64", "package": "com.phoenix.read",
            "app_version": "7.4.3.32", "version_code": 74332, "sdk_version": "3.7.0-rc.34-fanqie-xiaoshuo",
            "sdk_target_version": 29, "git_hash": "3a88f4e", "os": "Android", "os_version": "16", "os_api": 36,
            "device_model": "25053RT47C", "device_brand": "Redmi", "device_manufacturer": "Redmi",
            "cpu_abi": "arm64-v8a", "release_build": "b5e187f", "density_dpi": 520, "display_density": "mdpi",
            "resolution": "1280x2772", "language": "zh", "timezone": 8, "access": "wifi", "not_request_sender": 0,
            "carrier": "CHINA MOBILE", "mcc_mnc": "46000", "rom": "eng.root.20231116.160340",
            "rom_version": "W528JS release-keys", "cdid": cdid,
            "sig_hash": "56a962410c494bbaf0b58dba20cae56f",
            "openudid": (0..<8).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined(),
            "clientudid": UUID().uuidString.lowercased(), "ipv6_list": [String](), "region": "CN",
            "tz_name": "Asia/Shanghai", "tz_offset": 28800, "sim_region": "cn", "sim_serial_number": [String](),
            "oaid_may_support": false, "req_id": UUID().uuidString.lowercased(), "device_platform": "android",
            "custom": ["account_region_src": "fallback", "account_region": "cn", "host_bit": 64, "dragon_device_type": "phone"],
            "pre_installed_channel": "", "apk_first_install_time": now, "is_system_app": 0,
            "sdk_flavor": "china", "guest_mode": 0,
        ]
        let payload: [String: Any] = ["magic_tag": "ss_app_log", "header": header, "_gen_time": now]
        guard let json = try? JSONSerialization.data(withJSONObject: payload) else {
            throw HGPlaybackError.registration
        }
        let random32 = (0..<32).map { _ in UInt8.random(in: 0...255) }
        let body = Data(HGttEncrypt.encrypt(payload: [UInt8](json), random32: random32))
        let headers = [
            "User-Agent": Self.playbackUA,
            "Accept": "application/json",
            "Content-Type": "application/octet-stream;tt-data=a",
            "log-encode-type": "gzip", "x-ss-dp": "8662", "x-ss-req-ticket": String(now),
            "x-vc-bdturing-sdk-version": "4.0.3.cn", "lc": "101", "sdk-version": "2",
            "passport-sdk-version": "5051452", "x-neptune": "-8|50:51:59:30:40:47:49:39",
            "x-ss-stub": HGMD5.hex([UInt8](body)).uppercased(),
        ]
        guard let (data, response) = try? await http(Self.registerURL, method: "POST", headers: headers, body: body),
              response.statusCode == 200,
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw HGPlaybackError.registration
        }
        let code = (obj["code"] as? Int) ?? (obj["Code"] as? Int) ?? 0
        guard code == 0 else { throw HGPlaybackError.registration }
        func idString(_ key: String) -> String? {
            if let s = obj[key] as? String, !s.isEmpty, s != "0" { return s }
            if let n = obj[key] as? Int, n > 0 { return String(n) }
            return nil
        }
        guard let deviceId = idString("device_id"), let iid = idString("install_id") else {
            throw HGPlaybackError.registration
        }
        let dev = HGDevice(deviceId: deviceId, installId: iid, cdid: cdid,
                           cookie: "install_id=\(iid); store-region=cn-bj; store-region-src=did")
        saveDevice(dev)
        bornAt[deviceId] = Date()
        trace.append("注OK")
        return dev
    }

    // MARK: 取址

    /// 一集的播放流（zfdang 同款重试阶梯）：
    ///   当前设备全线路空 → 若是刚注册的新设备，等 1.5s 跨集群同步后重试同一设备
    ///   仍空 → 换新设备再来一轮（30s 最小间隔，防注册风暴）→ 新设备同样给同步重试
    ///   仍空 → 基准保底设备最后一试 → 全空才报「通道受限」并附逐段诊断
    func resolve(_ episodeId: String) async throws -> HGPlaybackStream {
        trace = []
        let dev = try await ensureDevice()
        if let stream = try await attempt(dev, episodeId) { return stream }
        if Date().timeIntervalSince(lastRotate) >= Self.rotateMinInterval {
            lastRotate = Date()
            let fresh = try await registerDevice()
            if let stream = try await attempt(fresh, episodeId) { return stream }
        } else {
            trace.append("换设备冷却中")
        }
        if let stream = try await attempt(Self.benchDevice, episodeId) { return stream }
        throw HGPlaybackError.emptyResponse(trace.joined(separator: " "))
    }

    /// 单台设备取址：全空且设备年龄 < 同步窗口 ⇒ 等 1.5s 重试同一设备；全空记 60s 冷却
    private func attempt(_ dev: HGDevice, _ episodeId: String) async throws -> HGPlaybackStream? {
        if let until = cooldownUntil[dev.deviceId], Date() < until {
            trace.append("设备冷却中")
            return nil
        }
        if let stream = try await tryHosts(episodeId, device: dev) { return stream }
        if let born = bornAt[dev.deviceId], Date().timeIntervalSince(born) < Self.freshSyncWindow {
            trace.append("新设备同步等待")
            try? await Task.sleep(nanoseconds: Self.freshRetryDelay)
            if let stream = try await tryHosts(episodeId, device: dev) { return stream }
        }
        cooldownUntil[dev.deviceId] = Date().addingTimeInterval(Self.cooldownSeconds)
        return nil
    }

    private func tryHosts(_ episodeId: String, device: HGDevice) async throws -> HGPlaybackStream? {
        // ⭐⭐⭐ 2026-12-26：先打**单集版** video_tab（红果新版端点，多集版已全空）
        if let stream = try await trySingle(episodeId, device: device) { return stream }
        for (idx, api) in Self.tabAPIs.enumerated() {
            let tag = ["b", "h", "l"][idx]
            let ticket = Int(Date().timeIntervalSince1970 * 1000)
            let ts = ticket / 1000
            let query = hgPythonURLEncode([
                ("aid", "8662"), ("app_name", "novelread"), ("version_code", "74332"),
                ("version_name", "7.4.3.32"), ("channel", "vivo_8662_64"), ("device_platform", "android"),
                ("device_type", "PGT-AN10"), ("os_version", "12"), ("update_version_code", "74332"),
                ("iid", device.installId), ("cdid", device.cdid), ("device_id", device.deviceId),
                ("video_id", episodeId), ("video_id_type", "0"), ("device_level", "1"),
                ("need_all_video_definition", "1"), ("need_mp4_align", "0"), ("use_os_player", "0"),
                ("video_platform", "1024"), ("source", "0"), ("from_video_id", ""),
                ("ts", String(ts)), ("_rticket", String(ticket)),
            ])
            var headers = [
                "User-Agent": Self.videoUA,
                "Accept": "application/json; charset=utf-8,application/x-protobuf",
                "Content-Type": "application/json; charset=UTF-8",
                "sdk-version": "2", "x-xs-from-web": "0",
                "passport-sdk-version": "5051452", "x-ss-dp": "8662",
                "Cookie": device.cookie,
            ]
            let signed = hgSignPlayer(query: query, ts: UInt64(ts),
                                      randField: UInt32.random(in: 0...UInt32.max),
                                      ladonRandom: (0..<4).map { _ in UInt8.random(in: 0...255) })
            for (k, v) in signed { headers[k] = v }
            guard let (data, response) = try? await http(api + "?" + query, method: "GET", headers: headers) else {
                trace.append("\(tag):网错")
                continue
            }
            guard response.statusCode == 200 else {
                trace.append("\(tag):\(response.statusCode)")
                continue
            }
            guard !data.isEmpty else {
                trace.append("\(tag):空")
                continue
            }
            if let stream = try parseStream(data, episodeId: episodeId) { return stream }
            trace.append("\(tag):无模型")
        }
        return nil
    }

    /// 单集版 video_tab：GET + player 签名（74332 参数 + need_all_video_definition=true）→ 解析
    private func trySingle(_ episodeId: String, device: HGDevice) async throws -> HGPlaybackStream? {
        let ticket = Int(Date().timeIntervalSince1970 * 1000)
        let ts = ticket / 1000
        let query = hgPythonURLEncode([
            ("aid", "8662"), ("app_name", "novelread"), ("version_code", "74332"), ("version_name", "7.4.3.32"),
            ("channel", "vivo_8662_64"), ("device_platform", "android"), ("device_type", "PGT-AN10"),
            ("os_version", "12"), ("update_version_code", "74332"),
            ("iid", device.installId), ("cdid", device.cdid), ("device_id", device.deviceId),
            ("video_id", episodeId), ("video_id_type", "0"), ("device_level", "1"),
            ("need_all_video_definition", "true"), ("need_mp4_align", "false"), ("use_os_player", "false"),
            ("video_platform", "1024"), ("source", "0"), ("from_video_id", ""),
            ("ts", String(ts)), ("_rticket", String(ticket)),
        ])
        var headers = [
            "User-Agent": Self.videoUA,
            "Accept": "application/json; charset=utf-8,application/x-protobuf",
            "Content-Type": "application/json; charset=UTF-8",
            "sdk-version": "2", "x-xs-from-web": "0",
            "passport-sdk-version": "5051452", "x-ss-dp": "8662",
            "Cookie": device.cookie,
        ]
        let signed = hgSignPlayer(query: query, ts: UInt64(ts),
                                  randField: UInt32.random(in: 0...UInt32.max),
                                  ladonRandom: (0..<4).map { _ in UInt8.random(in: 0...255) })
        for (k, v) in signed { headers[k] = v }
        guard let (data, response) = try? await http(Self.singleTabAPI + "?" + query, method: "GET", headers: headers) else {
            trace.append("单:网错")
            return nil
        }
        guard response.statusCode == 200 else {
            trace.append("单:\(response.statusCode)")
            return nil
        }
        guard !data.isEmpty else {
            trace.append("单:空")
            return nil
        }
        if let stream = try parseSingle(data, episodeId: episodeId) { return stream }
        trace.append("单:无模型")
        return nil
    }

    /// 单集版响应：data.video_model（JSON 字符串 / 对象 / base64 JSON）→ 选兼容流
    private func parseSingle(_ data: Data, episodeId: String) throws -> HGPlaybackStream? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let payload = root["data"] as? [String: Any] ?? root
        var model = payload["video_model"] as? [String: Any]
        if let text = payload["video_model"] as? String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("{") {
                model = (try? JSONSerialization.jsonObject(with: Data(trimmed.utf8))) as? [String: Any]
            } else if let raw = Data(base64Encoded: trimmed) {
                model = (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any]
            }
        }
        guard let info = model else { return nil }
        return try buildStream(info)
    }

    /// video_model_data[vid].video_model（字符串内嵌 JSON）→ 选兼容流
    private func parseStream(_ data: Data, episodeId: String) throws -> HGPlaybackStream? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let rows = ((root["data"] as? [String: Any])?["video_model_data"] as? [String: Any])
            ?? (root["video_model_data"] as? [String: Any])
        guard let entry = rows?[episodeId] as? [String: Any] else { return nil }
        var model = entry["video_model"] as? [String: Any]
        if let text = entry["video_model"] as? String {
            model = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
        }
        guard let info = model else { return nil }
        return try buildStream(info)
    }

    /// video_list → 选兼容流（多集版 / 单集版共用）
    private func buildStream(_ info: [String: Any]) throws -> HGPlaybackStream? {
        var items = [[String: Any]]()
        if let list = info["video_list"] as? [[String: Any]] { items = list }
        else if let dict = info["video_list"] as? [String: Any] {
            items = dict.values.compactMap { $0 as? [String: Any] }
        }
        let keySeed = (info["key_seed"] as? String).flatMap { Data(base64Encoded: $0) }

        struct Candidate {
            let item: [String: Any]
            let rank: Int
            let pixels: Int
            let quality: String
            let codec: String
        }
        var candidates = [Candidate]()
        var sawBytevc2 = false
        for item in items {
            var meta = item["video_meta"] as? [String: Any]
            if let text = item["video_meta"] as? String {
                meta = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
            }
            let codec = ((item["codec_type"] as? String) ?? (meta?["codec_type"] as? String) ?? "").lowercased()
            let rank: Int
            if ["h264", "avc", "avc1"].contains(codec) { rank = 0 }
            else if ["hevc", "h265", "hvc1", "hev1", "bytevc1"].contains(codec) { rank = 1 }
            else if ["bytevc2", "bvc2"].contains(codec) { sawBytevc2 = true; continue }
            else { continue }
            let quality = (item["quality_desc"] as? String) ?? (item["definition"] as? String)
                ?? (meta?["definition"] as? String) ?? ""
            let pixels = Int(quality.filter(\.isNumber)) ?? 0
            candidates.append(Candidate(item: item, rank: rank, pixels: pixels, quality: quality, codec: codec))
        }
        guard !candidates.isEmpty else {
            if sawBytevc2 { throw HGPlaybackError.unsupportedCodec }
            return nil
        }
        // 分辨率高者优先，同分辨率 H.264 优先（参考 auto 排序）
        candidates.sort { a, b in
            a.pixels != b.pixels ? a.pixels > b.pixels : a.rank < b.rank
        }
        let best = candidates[0]
        let encryptInfo = best.item["encrypt_info"] as? [String: Any]
        let spadeA = (best.item["spade_a"] as? String) ?? (encryptInfo?["spade_a"] as? String)
        var keyHex: String?
        if let spade = spadeA, !spade.isEmpty {
            guard let key = hgDeriveContentKey(spade) else { throw HGPlaybackError.invalidResponse }
            keyHex = key.map { String(format: "%02x", $0) }.joined()
        } else if let info = encryptInfo {
            let flag = info["encrypt"]
            let encrypted = !((flag as? Bool) == false || (flag as? Int) == 0 || (flag as? String) == "0" || (flag as? String) == "false")
            if encrypted { throw HGPlaybackError.invalidResponse }
        }
        var rawURLs = [String]()
        if let u = best.item["main_url"] as? String { rawURLs.append(u) }
        if let u = best.item["backup_url"] as? String { rawURLs.append(u) }
        if let list = best.item["backup_url_list"] as? [String] { rawURLs += list }
        var urls = [String]()
        for raw in rawURLs where !raw.isEmpty {
            let decoded: String?
            if let seed = keySeed {
                decoded = hgDecryptSpadeURL(raw, seed: [UInt8](seed))
            } else {
                decoded = raw.replacingOccurrences(of: "\\/", with: "/")
                    .replacingOccurrences(of: "\\u0026", with: "&")
                    .replacingOccurrences(of: "&amp;", with: "&")
            }
            guard let text = decoded, let url = URL(string: text),
                  url.scheme == "https", url.user == nil, url.password == nil,
                  url.port == nil || url.port == 443,
                  let host = url.host,
                  Self.mediaDomains.contains(where: { host == $0 || host.hasSuffix("." + $0) }) else { continue }
            if !urls.contains(text) { urls.append(text) }
        }
        guard let first = urls.first else { throw HGPlaybackError.invalidResponse }
        return HGPlaybackStream(url: first, backups: Array(urls.dropFirst()),
                                contentKeyHex: keyHex,
                                codec: best.codec == "bytevc1" ? "hevc" : best.codec,
                                quality: best.quality)
    }

    // MARK: 下载

    /// 整集下载（带 App UA；主地址失败轮备用地址）
    func download(_ stream: HGPlaybackStream) async throws -> Data {
        for url in [stream.url] + stream.backups {
            if let (data, response) = try? await http(url, method: "GET", headers: ["User-Agent": Self.playbackUA]),
               response.statusCode == 200, !data.isEmpty {
                return data
            }
        }
        throw HGPlaybackError.network
    }

    /// 下载 + （需要时）解密 + 落缓存文件 ⇒ 直接给 AVPlayerItem(url:)
    func prepare(_ episodeId: String) async throws -> URL {
        if let cached = HGEpisodeCache.cached(episodeId) { return cached }
        let stream = try await resolve(episodeId)
        let data = try await download(stream)
        let mp4: Data
        if let hex = stream.contentKeyHex {
            mp4 = try HGMP4.decrypt(data, key: hgHexBytes(hex))
        } else {
            mp4 = data
        }
        return try HGEpisodeCache.store(mp4, episodeId: episodeId)
    }

    // MARK: HTTP

    private func http(_ url: String, method: String, headers: [String: String], body: Data? = nil) async throws -> (Data, HTTPURLResponse) {
        guard let u = URL(string: url) else { throw HGPlaybackError.network }
        var request = URLRequest(url: u)
        request.httpMethod = method
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        request.httpBody = body
        return try await withCheckedThrowingContinuation { continuation in
            let task = session.dataTask(with: request) { data, response, error in
                if let data = data, let response = response as? HTTPURLResponse {
                    continuation.resume(returning: (data, response))
                } else {
                    continuation.resume(throwing: error ?? HGPlaybackError.network)
                }
            }
            task.resume()
        }
    }
}

/// 解密后的分集文件缓存（tmp 目录；只留最近 4 集，别的顺手清掉）
enum HGEpisodeCache {
    static var directory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("hg-episodes", isDirectory: true)
    }

    static func cached(_ episodeId: String) -> URL? {
        let url = directory.appendingPathComponent(episodeId + ".mp4")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func store(_ data: Data, episodeId: String) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(episodeId + ".mp4")
        try data.write(to: url)
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        if files.count > 4 {
            let sorted = files.sorted { a, b in
                let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return da > db
            }
            for old in sorted.dropFirst(4) where old.lastPathComponent != episodeId + ".mp4" {
                try? FileManager.default.removeItem(at: old)
            }
        }
        return url
    }
}