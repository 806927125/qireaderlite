import Foundation

// ⭐⭐⭐ 轻阅加的（**不是柴阅上游的文件**）—— 汉字注音（拼音）的排图层钩子（build 1033）⭐⭐⭐
//
// 为什么放 ReaderKit：拼音要画在**每个字的上方** ⇒ 只有分页层（ChapterLayout）知道每个字的矩形
//   ⇒ 读音函数由宿主注入（`ReaderPinyin.install`），开关读 UserDefaults 的 `reader.pinyin`
//   ⇒ 网页主题那条路（ChaiyueReader/WebReaderEngine.rubyHTML）吃的是**同一份**读音与开关
//   ⇒ 两条渲染路（原生分页 / 网页主题）注音口径一致 ⭐
//
// ⚠️ 宿主没注入 / 开关是关 ⇒ `readings == nil` 或 `isEnabled == false` ⇒ 什么都不画（零影响）
public enum ReaderRuby {
    /// 设置页写的那个键（宿主 `@AppStorage("reader.pinyin")` 同一把）
    public static let defaultsKey = "reader.pinyin"

    /// 宿主注入的读音提供者：文本 → (UTF-16 区间, 读音)
    nonisolated(unsafe) public static var readings: ((String) -> [(NSRange, String)])?

    /// 开没开（没注入读音表也算没开）
    public static var isEnabled: Bool {
        guard readings != nil else { return false }
        return UserDefaults.standard.bool(forKey: defaultsKey)
    }
}
