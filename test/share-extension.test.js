#!/usr/bin/env node
/**
 * 门禁：分享扩展（build 1050 · P4 补余）
 *
 *   ① 深链 share（Core/DeepLinkRoute）
 *   ② AppRouter.pendingShare
 *   ③ App 接住分享文本（handleShared：书源/分享码/进度码 直导；其余带回搜索）
 *   ④ ShareViewController（读分享文本 → qireaderlite://share?text= → open）
 *   ⑤ 分享扩展 Info.plist（NSExtension 配置）
 *   ⑥ pbxproj：新 target 定义 / 嵌入 / 依赖 / 属性记齐
 *   ⑦ 门禁登记
 */
const fs = require('fs');
const path = require('path');
const ROOT = path.resolve(__dirname, '..');
const read = (rel) => fs.readFileSync(path.join(ROOT, rel), 'utf8');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✓', m); } else { fail++; console.log('  ✗', m); } };

console.log('── ① 深链 share ──');
const dl = read('QiReaderLite/Core/DeepLinkRoute.swift');
ok(dl.includes('case share(String)'), 'DeepLinkRoute 加了 case share');
ok(dl.includes('case "share":') && dl.includes('return .share(q("text"))'), 'route：host=share → .share(text)');
const p4b = read('test/p4b-test.swift');
ok(p4b.includes('DeepLink.route(for: "qireaderlite://share?text=hello%20world") == .share("hello world")'), 'p4b swift 探针补了 share 深链断言');

console.log('── ② AppRouter ──');
const router = read('QiReaderLite/Features/Shortcuts/AppRouter.swift');
ok(router.includes('@Published var pendingShare: String?'), 'AppRouter 加了 pendingShare');
ok(router.includes('case .share(let text):') && router.includes('pendingShare = text; tab = 0'), 'apply(.share) 落 pendingShare 并回书架 tab');

console.log('── ③ App 接住分享文本 ──');
const app = read('QiReaderLite/App/QiReaderLiteApp.swift');
ok(app.includes('@ObservedObject private var router = AppRouter.shared'), 'App 盯 router');
ok(app.includes('.onChange(of: router.pendingShare) { _, v in handleShared(v) }'), 'pendingShare 变了就处理');
ok(app.includes('private func handleShared(_ text: String?)'), 'handleShared 在');
ok(app.includes('if ClipboardDetect.isHandled(kind) {') && app.includes('ClipboardImport.handle(t, kind: kind, store: sources, library: library)'), '书源/分享码/进度码 ⇒ 直接导入（同剪贴板一套）');
ok(app.includes('已把分享内容带到搜索') && app.includes('AppRouter.shared.search(String(t.prefix(60)))'), '其余文字/链接 ⇒ 带回搜索框');

console.log('── ④ ShareViewController ──');
const vc = read('QiReaderLiteShare/ShareViewController.swift');
ok(vc.includes('import UIKit') && vc.includes('final class ShareViewController: UIViewController'), 'ShareViewController 存在');
ok(vc.includes('extensionContext?.inputItems as? [NSExtensionItem]'), '读分享上下文');
ok(vc.includes('public.url') && vc.includes('public.plain-text'), '认链接和纯文字');
ok(vc.includes('comps.scheme = "qireaderlite"') && vc.includes('comps.host = "share"'), '拼 qireaderlite://share');
ok(vc.includes('URLQueryItem(name: "text"') && vc.includes('String(cleaned.prefix(2000))'), '带 text 参数（限 2000 字）');
ok(vc.includes('extensionContext?.open(url)') && vc.includes('completeRequest(returningItems: nil)'), '打开主 App 并交卷');
ok(vc.includes('没读到可分享的文字或链接') && vc.includes('打不开轻阅'), '失败时说人话');

console.log('── ⑤ 分享扩展 Info.plist ──');
const spl = read('QiReaderLiteShare/Info.plist');
ok(spl.includes('com.apple.share-services'), 'NSExtensionPointIdentifier = share-services');
ok(spl.includes('$(PRODUCT_MODULE_NAME).ShareViewController'), 'NSExtensionPrincipalClass 指 ShareViewController');
ok(spl.includes('NSExtensionActivationSupportsText') && spl.includes('NSExtensionActivationSupportsWebURLWithMaxCount'), '激活规则：文字 + 链接');
ok(spl.includes('轻阅分享'), '显示名「轻阅分享」');

console.log('── ⑥ pbxproj ──');
const pb = read('QiReaderLite.xcodeproj/project.pbxproj');
ok(pb.includes('FE0000000000000000000052 /* QingYueShare */ = {') && pb.includes('productType = "com.apple.product-type.app-extension";') && pb.includes('productReference = FE0000000000000000000051 /* QingYueShare.appex */;'), '新 PBXNativeTarget QingYueShare（appex）');
ok(pb.includes('PRODUCT_BUNDLE_IDENTIFIER = com.qireaderlite.app.share;'), 'bundle id = com.qireaderlite.app.share');
ok(pb.includes('INFOPLIST_FILE = QiReaderLiteShare/Info.plist;'), 'INFOPLIST 指 QiReaderLiteShare/Info.plist');
ok(!pb.includes('QiReaderLiteShare.entitlements'), '分享扩展不带 entitlements（不靠 App Group）');
ok(pb.includes('FE000000000000000000005C /* QingYueShare.appex in Embed Foundation Extensions */ = {isa = PBXBuildFile; fileRef = FE0000000000000000000051 /* QingYueShare.appex */;'), 'embed build file 指向分享 appex 产物');
ok(pb.split('FE000000000000000000005C /* QingYueShare.appex in Embed Foundation Extensions */,').length - 1 === 1, 'embed phase 的 files 里有它');
ok((pb.split('FE000000000000000000005B /* PBXTargetDependency */,').length - 1) === 1, 'app target 的 dependencies 里有分享扩展依赖');
ok(pb.split('\t\t\t\tFE0000000000000000000052 /* QingYueShare */,').length - 1 === 1, 'project targets 里有 QingYueShare');
ok(pb.includes('\t\t\t\t\tFE0000000000000000000052 = {\n\t\t\t\t\t\tCreatedOnToolsVersion = 26.5;'), 'TargetAttributes 里有 0052');
ok(pb.includes('FE0000000000000000000050 /* QiReaderLiteShare */ = {') && pb.includes('path = QiReaderLiteShare;'), '同步文件夹 QiReaderLiteShare 在');
ok(pb.includes('FE000000000000000000005D /* Exceptions for "QiReaderLiteShare" folder in "QingYueShare" target */') && pb.trimEnd().split('{').length === pb.trimEnd().split('}').length, '异常集（Info.plist 不当源码）在、括号配平');
// 所有 FE 引用都能在定义里找到
const defs = new Set([...pb.matchAll(/^\t\t(FE[0-9A-F]{22})( \/\*.*?\*\/)? = \{/gm)].map((m) => m[1]));
const refs = new Set([...pb.matchAll(/FE[0-9A-F]{22}/g)].map((m) => m[0]));
const missing = [...refs].filter((r) => !defs.has(r));
ok(defs.size >= 47 && missing.length === 0, '所有对象 ID 都有定义（缺 ' + missing.join(',') + '）');

console.log('── ⑦ 门禁登记 ──');
const rag = read('test/run-all-gates.sh');
ok(rag.includes('share-extension:test/share-extension.test.js'), '全量门禁 node 列表登记 share-extension');
ok(rag.includes('mutation-share-extension.sh'), '全量门禁变异循环登记 mutation-share-extension.sh');

console.log('\n通过 ' + pass + ' / 失败 ' + fail);
process.exit(fail ? 1 : 0);
