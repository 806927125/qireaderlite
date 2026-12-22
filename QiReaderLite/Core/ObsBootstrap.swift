import Foundation
import ChaiyueReader

/// ⭐⭐⭐⭐⭐ **观测引擎的启动接线**（2026-12-22 · ③ 观测引擎）⭐⭐⭐⭐⭐
///
/// ⚠️ **为什么单独一个文件**：条漫在**柴阅 vendor 包**（ChaiyueReader）里
///   ⇒ vendor **不能引用宿主模块**的 ObsBus（跨模块反向依赖 ⇒ 编不过）⭐⭐⭐
/// ⇒ 所以走**单向钩子**：vendor 打点 → 这里接上 → 转发进观测总线 ⭐⭐⭐
///
/// ⚠️ 这里 import ChaiyueReader 是**安全的**：宿主自己的书/章类型叫 Book/Chapter，
///   与柴阅的同名类型会撞 ⇒ 宿主一律用 QiBook/QIChapter 别名（见 ChaiyueReaderAdapter）⭐⭐⭐
enum ObsBootstrap {

    /// 在 App 启动时调一次
    static func start() {
        ComicPerfHooks.onSample = { sample in
            var tags: [String: String] = [:]
            if !sample.detail.isEmpty { tags["d"] = sample.detail }
            // ⭐⭐⭐ 条漫的热点归 **image 域**（图片管线）⇒ 名字前缀区分来源 ⭐⭐⭐
            ObsBus.shared.record(.image, "comic." + sample.name, value: sample.ms, tags: tags)
        }
    }
}
