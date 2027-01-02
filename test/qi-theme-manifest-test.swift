import Foundation

/// **探针：栖阅主题包（.qitheme）manifest 解析 + 映射**（build 1093）
///
/// ⚠️ 入口文件必须叫 `main.swift`（swiftc 顶层代码限制）⇒ 门禁会把它拷成 main.swift
var __passes = 0
var __fails = 0
func check(_ cond: Bool, _ msg: String) {
    if cond { __passes += 1; print("  ✅ " + msg) }
    else { __fails += 1; print("  ❌ " + msg) }
}

// 真样例：用户给的 剑来.qitheme 里的 manifest.json（原样，只去掉转义层级）
let jianLaiJSON = """
{
  "accentColorHex": "97312C",
  "bookshelfHeaderStyle": "librarySearch",
  "coverImageFiles": [],
  "darkPrimaryTextColorHex": "EEE8DC",
  "darkSecondaryTextColorHex": "C2C3BA",
  "darkTertiaryTextColorHex": "979E99",
  "defaultBackground": {
    "backgroundImageFile": "backgrounds/bg_default_light.jpg",
    "backgroundImageOpacity": 0.85,
    "darkBackgroundImageOpacity": 0.095,
    "darkPrimaryColorHex": "172024",
    "darkSecondaryColorHex": "1D292D",
    "lightPrimaryColorHex": "EFEBE1",
    "lightSecondaryColorHex": "E6E3D8"
  },
  "disableGlassEffect": false,
  "enableFrostedGlass": true,
  "fontFamily": "JianLaiAWan-Semibold",
  "fontFiles": ["fonts/JianLaiAWan-Semibold.ttf"],
  "forceDefaultCover": false,
  "frostedGlassOpacity": 1,
  "glowIntensity": 0,
  "id": "A2C2BFA2-39E5-4BAB-A32D-2F778BDBEB79",
  "isBuiltIn": false,
  "name": "剑来·墨物江湖·原比例淡印版",
  "readerToolbarIcons": {
    "chapterList": {"imageFileName": "icons/rtb_chapterList.png", "type": "custom"},
    "search": {"imageFileName": "icons/rtb_search.png", "type": "custom"},
    "settings": {"imageFileName": "icons/rtb_settings.png", "type": "custom"},
    "speech": {"imageFileName": "icons/rtb_speech.png", "type": "custom"}
  },
  "splashEnabled": true,
  "splashImageFiles": ["covers/splash_0.jpg"],
  "tabIcons": {
    "bookshelf": {"imageFileName": "icons/tab_bookshelf.png", "type": "custom"},
    "explore": {"imageFileName": "icons/tab_explore.png", "type": "custom"},
    "fileManager": {"imageFileName": "icons/tab_fileManager.png", "type": "custom"},
    "search": {"imageFileName": "icons/tab_search.png", "type": "custom"},
    "settings": {"imageFileName": "icons/tab_settings.png", "type": "custom"},
    "stats": {"imageFileName": "icons/tab_stats.png", "type": "custom"}
  }
}
"""

print("── ① 解析真实 剑来.qitheme 清单 ──")
let m = QiThemeManifestParser.parse(Data(jianLaiJSON.utf8))
check(m != nil, "① 解析成功（不是 nil）")
if let m {
    check(m.name == "剑来·墨物江湖·原比例淡印版", "① name 解析对（\(m.name)）")
    check(m.accentHex == 0x97312C, "① accentColorHex = 0x97312C（暗红）")
    check(m.backgroundImageFile == "backgrounds/bg_default_light.jpg", "① 背景图路径")
    check(m.backgroundOpacity == 0.85, "① 浅色透明度 0.85")
    check(m.darkBackgroundOpacity == 0.095, "① 深色透明度 0.095")
    check(m.fontFiles == ["fonts/JianLaiAWan-Semibold.ttf"], "① 字体清单 1 个")
    check(m.splashImageFiles == ["covers/splash_0.jpg"], "① 开屏图 1 张")
    check(m.tabIconFiles.count == 6 && m.tabIconFiles["bookshelf"] == "icons/tab_bookshelf.png", "① tabIcons 6 个（bookshelf 路径对）")
    check(m.readerToolbarIconFiles.count == 4 && m.readerToolbarIconFiles["chapterList"] == "icons/rtb_chapterList.png", "① 阅读工具栏图标 4 个")
}

print("── ② 透明度 ⇒ 遮罩换算 ──")
if let l = QiThemeManifestParser.mask(fromOpacity: 0.85) {
    check(abs(l - 0.15) < 0.0001, "② 浅色 0.85 ⇒ 遮罩 0.15（\(l)）")
} else { check(false, "② 浅色 0.85 应给 0.15") }
if let d = QiThemeManifestParser.mask(fromOpacity: 0.095) {
    check(abs(d - 0.9) < 0.0001, "② 深色 0.095 ⇒ 遮罩截到上限 0.9（\(d)）")
} else { check(false, "② 深色 0.095 应给 0.9") }
check(QiThemeManifestParser.mask(fromOpacity: 1) == 0, "② 完全不透明 ⇒ 遮罩 0（图全露）")
check(QiThemeManifestParser.mask(fromOpacity: 0) == 0.9, "② 完全透明 ⇒ 遮罩 0.9（上限）")
check(QiThemeManifestParser.mask(fromOpacity: nil) == nil, "② 没给 ⇒ nil（沿用当前）")

print("── ③ hex 解析容错 ──")
check(QiThemeManifestParser.parseHex("97312C") == 0x97312C, "③ 裸 6 位")
check(QiThemeManifestParser.parseHex("#97312c") == 0x97312C, "③ # 前缀 + 小写")
check(QiThemeManifestParser.parseHex("0x97312C") == 0x97312C, "③ 0x 前缀")
check(QiThemeManifestParser.parseHex("12345") == nil, "③ 位数不对 ⇒ nil")
check(QiThemeManifestParser.parseHex("ZZZZZZ") == nil, "③ 非 hex ⇒ nil")
check(QiThemeManifestParser.parseHex(nil) == nil, "③ nil ⇒ nil")

print("── ④ 包内路径匹配（zip 套了一层根目录）──")
let paths = [
    "A2C2BFA2-39E5-4BAB-A32D-2F778BDBEB79/manifest.json",
    "A2C2BFA2-39E5-4BAB-A32D-2F778BDBEB79/backgrounds/bg_default_light.jpg",
    "A2C2BFA2-39E5-4BAB-A32D-2F778BDBEB79/icons/tab_bookshelf.png",
]
check(QiThemeManifestParser.entryPath("manifest.json", in: paths)?.hasSuffix("manifest.json") == true, "④ manifest.json 后缀匹配")
check(QiThemeManifestParser.entryPath("backgrounds/bg_default_light.jpg", in: paths) != nil, "④ 背景图后缀匹配")
check(QiThemeManifestParser.entryPath("icons/tab_bookshelf.png", in: paths)?.contains("icons/") == true, "④ Tab 图标后缀匹配")
check(QiThemeManifestParser.entryPath("nope.png", in: paths) == nil, "④ 找不到 ⇒ nil")

print("── ⑤ 映射表 + 容错 ──")
check(QiThemeManifestParser.tabKeyMap.count == 4, "⑤ Tab 映射 4 个（bookshelf/explore/search/settings）")
check(QiThemeManifestParser.tabKeyMap.allSatisfy { $0.ours == $0.theirs }, "⑤ ours == theirs（名字一致）")
let onlyID = QiThemeManifestParser.parse(Data("{\"id\":\"X1\"}".utf8))
check(onlyID?.name == "X1", "⑤ 只有 id ⇒ name 用 id 兜底")
check(QiThemeManifestParser.parse(Data("{}".utf8)) == nil, "⑤ 空 json ⇒ nil（不是主题包）")
check(QiThemeManifestParser.parse(Data("not json".utf8)) == nil, "⑤ 非 json ⇒ nil")
let symbolIcons = QiThemeManifestParser.parse(Data("{\"name\":\"A\",\"tabIcons\":{\"bookshelf\":{\"type\":\"symbol\",\"imageFileName\":\"star\"}}}".utf8))
check(symbolIcons?.tabIconFiles.isEmpty == true, "⑤ 非 custom（SF Symbol）的图标不认")

print((__fails == 0 ? "✅ " : "❌ ") + "通过 " + String(__passes) + " / 失败 " + String(__fails))
exit(__fails == 0 ? 0 : 1)
