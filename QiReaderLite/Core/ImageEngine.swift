import Foundation
import UIKit
import ImageIO

// ══════════════════════════════════════════════════════════════════
//  ⭐⭐⭐⭐⭐ **图片 / 纹理引擎（ImageEngine）**（2026-12-21 · ①）⭐⭐⭐⭐⭐
//
//  动机（条漫掉帧真凶）：
//   · 条漫按**固定 24M 像素**解码 ⇒ 一张长条漫画 ≈ 96MB ⇒ 内存缓存只装得下 1~2 张
//     ⇒ 滑过去就**重下载 + 重解码** ⇒ 滑动中疯狂掉帧 ⭐⭐⭐
//   · 宿主封面（CoverLoader）与条漫各写各的一套缓存 / 请求头 / 解码 ⭐⭐⭐
//
//  这一个引擎统一：**像素预算 / 两级缓存 / 缩样解码 / 预取窗口 / 请求头** ⭐⭐⭐
//
//  ⚠️ 纪律：
//   · 纯逻辑（`ImagePolicy`）在**独立文件** Core/ImagePolicy.swift ⇒ 沙盒 swiftc 真编真跑 ⭐⭐⭐
//   · 网络请求统一走 `AnalyzeUrl.request`（站方 `,{…}` 请求头后缀、cookie、UA 一份）⭐⭐⭐
//   · **热路径不许打日志**（缓存命中不打 ⇒ 滚动不刷屏）⭐⭐⭐
// ══════════════════════════════════════════════════════════════════

/// **图片 / 纹理引擎**（宿主层）
///
/// 对外只有三件事：
///   `load(url:pixelWidth:)`        取一张图（内存 → 磁盘 → 网络）
///   `prefetch(urls:visibleRange:radius:pixelWidth:)`  预取（可见窗口外 N 张，去重 + 并发上限）
///   `clearDiskCache()`              清磁盘缓存
final class ImageEngine: @unchecked Sendable {

    static let shared = ImageEngine()

    struct Result: @unchecked Sendable {
        /// ⭐⭐⭐ **CGImage（不是 UIImage）**⭐⭐⭐
        ///   ⇒ 后台解码路径**完全不碰 UIKit**（UIImage 属于 UIKit ⇒ 主线程门禁会拦）⭐⭐⭐
        ///   ⇒ UIImage 只在 @MainActor 的门面里造（CoverLoader）⭐⭐⭐
        let image: CGImage?
        let status: Int
        let bytes: Int
        var note: String = ""
        /// 命中来源：memory / disk / network
        var origin: String = "network"
    }

    /// 内存缓存：**按字节预算**（不是条数）⇒ 预算到了系统自己逐出
    private let memory: NSCache<NSString, CGImage> = {
        let c = NSCache<NSString, CGImage>()
        c.countLimit = 400
        c.totalCostLimit = 96 * 1024 * 1024   // 96MB 位图上限
        return c
    }()

    private let lock = NSLock()
    private var inflight: [String: Task<Result, Never>] = [:]
    private var prefetched: Set<String> = []

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.requestCachePolicy = .returnCacheDataElseLoad
        cfg.urlCache = URLCache(memoryCapacity: 8 * 1024 * 1024,
                                diskCapacity: 64 * 1024 * 1024,
                                diskPath: "qireaderlite-img")
        return URLSession(configuration: cfg)
    }()

    private let diskDir: URL = AppPaths.cacheDir.appendingPathComponent("img", isDirectory: true)
    /// 磁盘缓存上限（字节）
    private let diskCap: Int = 256 * 1024 * 1024
    private var writesSinceSweep = 0

    private init() {}

    // MARK: 内存

    func cached(url: String, pixelWidth: Int) -> CGImage? {
        memory.object(forKey: ImagePolicy.cacheKey(url: url, pixelWidth: pixelWidth) as NSString)
    }

    // MARK: 取图

    /// 取一张图（内存 → 磁盘 → 网络）
    /// - Parameters:
    ///   - request: 已经拼好头的请求（`AnalyzeUrl.request` 出来的）；nil ⇒ 引擎自己拼
    func load(url: String, request: URLRequest? = nil, pixelWidth: Int) async -> Result {
        let key = ImagePolicy.cacheKey(url: url, pixelWidth: pixelWidth)

        if let hit = cached(url: url, pixelWidth: pixelWidth) {
            // ⭐⭐⭐ **观测引擎**：命中也记一条（命中率高 ⇒ 就不用重下）⭐⭐⭐
            ObsBus.shared.record(.image, "load", value: 0, tags: ["origin": "memory"])
            return Result(image: hit, status: 200, bytes: 0, origin: "memory")
        }

        // 同址合流：多个视图同时要同一张图 ⇒ 只下一次
        lock.lock()
        if let task = inflight[key] {
            lock.unlock()
            return await task.value
        }
        let task = Task<Result, Never>.detached(priority: .userInitiated) { [self] in
            await self.fetch(url: url, request: request, pixelWidth: pixelWidth, key: key)
        }
        inflight[key] = task
        lock.unlock()

        let result = await task.value
        lock.lock()
        inflight[key] = nil
        lock.unlock()
        return result
    }

    /// 下载 + 磁盘缓存 + 缩样解码（**全在后台** ⇒ 不占主线程）
    private func fetch(url: String, request: URLRequest?, pixelWidth: Int, key: String) async -> Result {
        // ① 磁盘缓存
        if let data = readDisk(key: key) {
            let __t0 = Date()
            if let img = Self.downsample(data, maxPixel: pixelWidth) {
                put(img, key: key)
                // ⭐⭐⭐ **观测引擎（2026-12-22 · ③）：解码耗时进 image 域** ⭐⭐⭐
                ObsBus.shared.record(.image, "load", value: Date().timeIntervalSince(__t0) * 1000,
                                    tags: ["origin": "disk", "bytes": String(data.count),
                                           "px": String(pixelWidth)])
                return Result(image: img, status: 200, bytes: data.count, origin: "disk")
            }
        }

        // ② 网络
        let req: URLRequest
        if let request {
            req = request
        } else if let made = AnalyzeUrl.request(url) {
            req = made
        } else {
            return Result(image: nil, status: -1, bytes: 0, note: "URL 解析失败")
        }
        // ⭐ 限速与反爬（build 1044 · P3-4）：图片按主机礼让 + 记一次响应（403/429 ⇒ 冷却该主机）
        let paceHost = HostPacer.host(of: req.url?.absoluteString ?? url) ?? ""
        if !paceHost.isEmpty, RateLimitPolicy.imagePacing() {
            await HostPacer.shared.waitTurn(host: paceHost)
        }
        do {
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
            if !paceHost.isEmpty { HostPacer.shared.noteResponse(host: paceHost, statusCode: code) }
            guard code == 200 else { return Result(image: nil, status: code, bytes: data.count, note: "HTTP " + String(code)) }
            writeDisk(data, key: key)
            let __t0 = Date()
            guard let img = Self.downsample(data, maxPixel: pixelWidth) else {
                return Result(image: nil, status: code, bytes: data.count, note: "解码失败")
            }
            // ⭐⭐⭐ **观测引擎（2026-12-22 · ③）：解码耗时 + 来源进 image 域** ⭐⭐⭐
            ObsBus.shared.record(.image, "load", value: Date().timeIntervalSince(__t0) * 1000,
                                tags: ["origin": "network", "bytes": String(data.count),
                                       "px": String(pixelWidth)])
            put(img, key: key)
            return Result(image: img, status: code, bytes: data.count, origin: "network")
        } catch {
            // ⚠️ 语义与旧 CoverLoader 逐字对齐：取消=-999（不算失败）、其它失败=-1 ⭐⭐⭐
            let nsErr = error as NSError
            if nsErr.domain == NSURLErrorDomain, nsErr.code == NSURLErrorCancelled {
                return Result(image: nil, status: -999, bytes: 0)
            }
            return Result(image: nil, status: -1, bytes: 0, note: error.localizedDescription)
        }
    }

    private func put(_ img: CGImage, key: String) {
        // ⚠️ bytesPerRow/height 是 Int32 ⇒ 必须转 Int（NSCache.cost 是 Int）⭐⭐⭐
        let cost = Int(img.bytesPerRow) * Int(img.height)
        memory.setObject(img, forKey: key as NSString, cost: max(cost, 1))
    }

    // MARK: 预取

    /// ⭐⭐⭐ **预取**：可见窗口外 N 张 ⇒ 去重 + 不阻塞前台 ⭐⭐⭐
    ///
    /// - Parameter urls: 全量候选（可见的也在里面 ⇒ **按窗口裁剪**）
    func prefetch(urls: [String], visibleRange: Range<Int>, radius: Int, pixelWidth: Int) {
        guard radius > 0, !urls.isEmpty else { return }
        let window = ImagePolicy.prefetchWindow(visibleCount: visibleRange.count, radius: radius)
        let lo = max(0, visibleRange.lowerBound + window.lowerBound)
        let hi = min(urls.count, visibleRange.lowerBound + window.upperBound)
        guard lo < hi else { return }
        for i in lo..<hi {
            let url = urls[i]
            let key = ImagePolicy.cacheKey(url: url, pixelWidth: pixelWidth)
            lock.lock()
            let already = prefetched.contains(key) || inflight[key] != nil || memory.object(forKey: key as NSString) != nil
            if !already { prefetched.insert(key) }
            lock.unlock()
            guard !already else { continue }   // ⭐⭐⭐ 去重：同一张只预取一次 ⭐⭐⭐
            Task.detached(priority: .utility) { [weak self] in
                guard let self else { return }
                _ = await self.load(url: url, request: nil, pixelWidth: pixelWidth)
                self.lock.lock()
                self.prefetched.remove(key)
                self.lock.unlock()
            }
        }
    }

    // MARK: 磁盘缓存

    private func diskURL(for key: String) -> URL {
        diskDir.appendingPathComponent(ImagePolicy.diskName(for: key))
    }

    private func readDisk(key: String) -> Data? {
        let url = diskURL(for: key)
        guard let data = try? Data(contentsOf: url) else { return nil }
        // 碰到就续命（LRU 靠 mtime）
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
        return data
    }

    private func writeDisk(_ data: Data, key: String) {
        let dir = diskDir
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = diskURL(for: key)
        try? data.write(to: url, options: .atomic)
        writesSinceSweep += 1
        if writesSinceSweep >= 8 { writesSinceSweep = 0; sweepDisk() }
    }

    /// 磁盘超上限 ⇒ 删最旧的（LRU）
    private func sweepDisk() {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: diskDir, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) else { return }
        var entries: [(url: URL, size: Int, date: Date)] = []
        var total = 0
        for it in items {
            let size = (try? it.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            let date = (try? it.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date.distantPast
            entries.append((it, size, date))
            total += size
        }
        guard total > diskCap else { return }
        entries.sort { $0.date < $1.date }
        var freed = 0
        for e in entries {
            if total - freed <= diskCap * 9 / 10 { break }
            try? fm.removeItem(at: e.url)
            freed += e.size
        }
    }

    /// 清磁盘缓存（设置页「清理缓存」用）
    @discardableResult
    func clearDiskCache() -> Int {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: diskDir, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var freed = 0
        for it in items {
            let size = (try? it.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            try? fm.removeItem(at: it)
            freed += size
        }
        memory.removeAllObjects()
        return freed
    }

    // MARK: 解码（缩样）

    /// ⭐⭐⭐ **按目标像素缩样解码**（不解原图 ⇒ 内存不会爆）⭐⭐⭐
    nonisolated static func downsample(_ data: Data, maxPixel: Int) -> CGImage? {
        let opts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        // ⚠️ 解析不出来就没有图（原来会退回整张位图 ⇒ 现在后台路径不碰界面层 ⇒ 直接 nil）⭐⭐⭐
        guard let src = CGImageSourceCreateWithData(data as CFData, opts as CFDictionary) else {
            return nil
        }
        let thumbOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(maxPixel, 32),
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary) else {
            return CGImageSourceCreateImageAtIndex(src, 0, nil)
        }
        return cg
    }
}
