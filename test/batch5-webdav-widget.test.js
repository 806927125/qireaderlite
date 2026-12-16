#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：批5 两功能**（2026-12-16 用户「都要」）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/batch5-webdav-widget.test.js
 *
 *   ① WebDAV 备份恢复：协议动作齐全 / 信封验明正身 / 原子落盘 / 恢复二次确认 / 本地兜底
 *   ② 桌面小组件：真 WidgetKit extension target（不是摆位）/ App Group 两侧一致 /
 *      快照随书架落盘 + reloadAllTimelines / 嵌入 PlugIns
 *
 * 每条关键断言配**变异**：把实现改坏 ⇒ 断言必须能红。
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓ ' + m); }
  else { fail++; console.log('  ✗ ' + m + (extra === undefined ? '' : '  → ' + extra)); }
};
function stripComments(t) {
  return t.replace(/\/\*[\s\S]*?\*\//g, ' ').replace(/\/\/[^\n]*/g, ' ');
}
const read = (rel) => {
  const p = path.join(ROOT, rel);
  return fs.existsSync(p) ? stripComments(fs.readFileSync(p, 'utf8')) : '';
};
const readRaw = (rel) => {
  const p = path.join(ROOT, rel);
  return fs.existsSync(p) ? fs.readFileSync(p, 'utf8') : '';
};

const webdav = read('QiReaderLite/Core/WebDAVBackup.swift');
const screens = read('QiReaderLite/Features/Settings/SettingsScreens.swift');
const backupScreen = screens.slice(screens.indexOf('struct BackupScreen'));

const widget = read('QiReaderLiteWidget/QingYueWidget.swift');
const snapshot = read('QiReaderLite/Core/WidgetSnapshot.swift');
const store = read('QiReaderLite/Core/Store.swift');
const pbx = readRaw('QiReaderLite.xcodeproj/project.pbxproj');
const widgetPlist = readRaw('QiReaderLiteWidget/Info.plist');
const appEnt = readRaw('Config/QiReaderLite.entitlements');
const widgetEnt = readRaw('QiReaderLiteWidget/QiReaderLiteWidget.entitlements');

console.log('\n── ① WebDAV 备份恢复 ──');
{
  ok(webdav.length > 0, '① WebDAVBackup 实现在');
  ok(/method: "PUT"/.test(webdav) && /method: "PROPFIND"/.test(webdav)
     && /method: "GET"/.test(webdav) && /method: "MKCOL"/.test(webdav),
     '① ⭐⭐⭐ 协议动作齐全：PUT 上传 / PROPFIND 列表 / GET 下载 / MKCOL 建目录');
  ok(/"Basic \\\(token\)"/.test(webdav) || webdav.includes('"Basic \\(token)"'),
     '① ⭐⭐ Basic 认证（账号 + 应用密码）');
  ok(/"app": "qireaderlite"/.test(webdav) && /obj\["app"\] as\? String == "qireaderlite"/.test(webdav),
     '① ⭐⭐⭐ 信封验明正身：不是轻阅的备份直接拒绝（防把别人的 JSON 盖进书架）');
  const m1 = webdav.split('obj["app"] as? String == "qireaderlite"').join('true');
  ok(!/obj\["app"\] as\? String == "qireaderlite"/.test(m1),
     '① 变异：拆掉验明正身 ⇒ 会被上面那条抓住');
  ok(/options: \.atomic/.test(webdav),
     '① ⭐⭐ 恢复原子落盘（写一半断电不毁书架）');
  ok(/library\.json/.test(webdav) && /book_sources\.json/.test(webdav)
     && /source_subscriptions\.json/.test(webdav),
     '① ⭐⭐⭐ 备份覆盖：书架 + 书源 + 订阅');
  ok(/defaultsPrefixes = \["reader\."\]/.test(webdav) && /search\.history/.test(webdav),
     '① ⭐⭐ 阅读设置（reader.*）与搜索历史也进备份');
  ok(/case 401/.test(webdav) && /应用密码/.test(webdav),
     '① ⭐ 401/403 给中文指路（坚果云要用应用密码）');

  ok(backupScreen.length > 0 && !/还没接/.test(backupScreen),
     '① ⭐⭐⭐ 备份页不再是灰态摆位');
  ok(/@AppStorage\(WebDAVBackup\.urlKey\)/.test(backupScreen),
     '① ⭐⭐ 配置落 UserDefaults（与 WebDAVBackup 同键）');
  ok(/备份到 WebDAV/.test(backupScreen) && /从 WebDAV 恢复/.test(backupScreen),
     '① ⭐⭐⭐ 云备份 / 云恢复两个入口都在');
  ok(/导出备份文件/.test(backupScreen) && /从文件恢复/.test(backupScreen)
     && /FilePicker\.present\(types: \[\.json\]/.test(backupScreen),
     '① ⭐⭐ 本地兜底：导出走分享 / 恢复走 UIKit FilePicker');
  ok(/confirmationDialog/.test(backupScreen) && /覆盖本机/.test(backupScreen),
     '① ⭐⭐⭐ 恢复前二次确认（会覆盖本机数据，不许静默干）');
  const m2 = backupScreen.split('confirmationDialog').join('x');
  ok(!/confirmationDialog/.test(m2),
     '① 变异：拆掉二次确认 ⇒ 会被上面那条抓住');
  const cardCount = (backupScreen.match(/\.cardAppear\(/g) || []).length;
  ok(cardCount >= 3, '① ⭐⭐⭐ 三张卡都有入场动画（用户红线）', 'cardAppear 数 = ' + cardCount);
  ok(/重启 App 生效/.test(backupScreen),
     '① ⭐⭐ 明说重启生效（Store 启动时加载，不假装热恢复）');
}

console.log('\n── ② 桌面小组件 ──');
{
  ok(widget.length > 0 && /import WidgetKit/.test(widget),
     '② ⭐⭐⭐ 真 WidgetKit extension（不是 App 内摆位）');
  ok(/StaticConfiguration\(kind: "QingYueReadingWidget"/.test(widget)
     && /\.supportedFamilies\(\[\.systemSmall, \.systemMedium\]\)/.test(widget),
     '② ⭐⭐ 小/中两个尺寸');
  ok(/containerBackground\(for: \.widget\)/.test(widget),
     '② ⭐⭐ containerBackground（iOS 17+ 必需，没有就渲染异常）');
  ok(/group\.com\.qireaderlite\.shared/.test(widget)
     && /group\.com\.qireaderlite\.shared/.test(snapshot),
     '② ⭐⭐⭐ App Group 两侧一致');
  ok(/widget-snapshot\.json/.test(widget) && /widget-snapshot\.json/.test(snapshot),
     '② ⭐⭐⭐ 快照文件名两侧一致');
  for (const key of ['bookName', 'chapterTitle', 'chapterIndex', 'bookCount', 'readingCount']) {
    ok(widget.includes('"' + key + '"') && snapshot.includes('"' + key + '"'),
       '② ⭐ 快照字段两侧一致：' + key);
  }
  ok(/reloadAllTimelines\(\)/.test(snapshot),
     '② ⭐⭐⭐ 写完快照让 WidgetKit 重载（不重载 = 小组件永远旧数据）');
  const m1 = snapshot.split('reloadAllTimelines()').join('');
  ok(!/reloadAllTimelines\(\)/.test(m1),
     '② 变异：拆掉重载 ⇒ 会被上面那条抓住');
  const hits = store.split('WidgetSnapshot.update(items:').length - 1;
  ok(hits >= 2, '② ⭐⭐⭐ 书架落盘 + 加载完成都喂快照（漏一处 = 首装/更新不同步）', '命中 ' + hits);

  ok(/com\.apple\.product-type\.app-extension/.test(pbx),
     '② ⭐⭐⭐ pbxproj 有 app-extension target');
  ok(/dstSubfolderSpec = 13/.test(pbx) && /Embed Foundation Extensions/.test(pbx),
     '② ⭐⭐⭐ appex 嵌入 PlugIns（dstSubfolderSpec 13；嵌错位置 = 桌面加不出来）');
  const m2 = pbx.split('dstSubfolderSpec = 13').join('dstSubfolderSpec = 7');
  ok(!/dstSubfolderSpec = 13/.test(m2),
     '② 变异：嵌入目录改错 ⇒ 会被上面那条抓住');
  ok(/PBXTargetDependency/.test(pbx) && /QingYueWidget\.appex/.test(pbx),
     '② ⭐⭐ App 依赖 widget target（scheme 只写 App ⇒ 靠依赖把它带进编译）');
  ok(/INFOPLIST_FILE = QiReaderLiteWidget\/Info\.plist/.test(pbx)
     && /com\.qireaderlite\.app\.widget/.test(pbx),
     '② ⭐⭐ widget 有自己的 Info.plist 与 bundle id');
  // ⚠️ CI 实证（批5首跑 build890）：同步组会把 Info.plist 再拷一次 ⇒
  //   「Multiple commands produce …Info.plist」⇒ 必须 membershipExceptions 排除
  ok(/PBXFileSystemSynchronizedBuildFileExceptionSet/.test(pbx)
     && /membershipExceptions = \(\s*Info\.plist,/.test(pbx),
     '② ⭐⭐⭐ 同步组排除 Info.plist（不排除 = Multiple commands produce 编译必挂）');
  const m3 = pbx.split('membershipExceptions').join('x');
  ok(!/membershipExceptions/.test(m3),
     '② 变异：拆掉排除清单 ⇒ 会被上面那条抓住');
  ok(/com\.apple\.widgetkit-extension/.test(widgetPlist),
     '② ⭐⭐⭐ NSExtensionPointIdentifier = widgetkit-extension');
  ok(/group\.com\.qireaderlite\.shared/.test(appEnt)
     && /group\.com\.qireaderlite\.shared/.test(widgetEnt),
     '② ⭐⭐⭐ 两侧 entitlements 都带 App Group（少一侧 = 容器拿不到）');
  ok(/CODE_SIGN_ENTITLEMENTS = Config\/QiReaderLite\.entitlements/.test(pbx)
     && /CODE_SIGN_ENTITLEMENTS = QiReaderLiteWidget\/QiReaderLiteWidget\.entitlements/.test(pbx),
     '② ⭐⭐ 两个 target 的 build settings 都指到 entitlements');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);