import SwiftUI
import LegadoEngine

/// ⭐⭐⭐⭐⭐ **书源变量 / 凭据 编辑面板**（从登录面板搬出来 · 2026-12-01）⭐⭐⭐⭐⭐
///
/// ⚠️⚠️⚠️ **为什么从登录面板里搬出来** ⭐⭐⭐⭐⭐
///   柴阅的结构（`SourceSheet` = 书源详情面板）里有「**变量设置**」「**登录与设置**」「**校验**」三行
///   ⇒ 「变量设置」是**书源级**的事（线路 / 凭据 / 番茄兜底），**不属于登录表单**⭐⭐⭐⭐⭐
///   ⇒ ⇒ 轻阅以前把它们全塞在登录面板里 ⇒ 观感跟柴阅差很远 ⇒ ⇒ 这一版按柴阅的层级归位 ⭐⭐⭐⭐⭐
///
/// ⭐⭐⭐ **代码是整块搬过来的**（逻辑一字未改）⇒ 变量 / 线路 / 番茄兜底的能力**零回退** ⭐⭐⭐
struct SourceVariablesSheet: View {
    let source: BookSource
    @Environment(\.dismiss) private var dismiss

    /// 站方变量（JSON）
    @State private var variableText = ""
    @State private var variableSaved = false
    @State private var varsSaved = false
    /// 线路测速
    @State private var probingHosts = false
    @State private var probeResult: String = ""
    @State private var bestHost: String = ""
    /// 番茄 sessionid（手动兜底）
    @State private var fqToken = ""
    @State private var fqTokenSaved = false
    /// 提示
    @State private var message = ""
    @State private var failed = false

    /// ⭐⭐⭐ 柴阅的配色（登录 / 详情面板同款）
    private var palette: ChaiyueLoginPalette { .chaiyue }

    // MARK: - 书源变量（线路/服务器）

    /// **书源变量**编辑（JSON）
    ///
    /// ⚠️ 为什么需要：🍅大灰狼把**服务器地址（线路）**存在书源变量里
    ///    （`source.getVariable()` → `getArguments(..., "server")`）。
    ///    它的 jsLib 里列了 **8 条线路**，不通就**逐条兜底**（每条等满请求超时）
    ///    ⇒ 设备上如果默认那条不通，详情页会**一直转圈一两分钟** ❗
    /// ⇒ 轻阅以前**没有变量编辑入口** ⇒ 用户没法手动换一条通的路。
    ///    现在给了：把 JSON 里的 `"server"` 改成线路地址即可 ✅
    /// 「本地 / 云端」开关 —— 写进站方变量的 `proxy` 键
    private var proxyBinding: Binding<String> {
        Binding(
            get: {
                // ⭐ 站方的 `proxy` 在**站方变量**里（`getArguments(source.getVariable(), 'proxy')`）⭐
                if let m = try? JSONSerialization.jsonObject(with: Data(variableText.utf8)) as? [String: Any],
                   let v = m["proxy"] as? String, !v.isEmpty { return v }
                return "云端"
            },
            set: { newValue in
                var m = (try? JSONSerialization.jsonObject(with: Data(variableText.utf8)) as? [String: Any]) ?? [:]
                m["proxy"] = newValue
                if let d = try? JSONSerialization.data(withJSONObject: m),
                   let t = String(data: d, encoding: .utf8) {
                    variableText = t
                }
                // ⭐⭐ 站方变量（站方 getVariable() 读它）+ 书源变量各留一份 ⭐
                //   ⭐⭐⭐ 走 `setHostMap` ⇒ **凭据形态的源不许被塞 map**（✿UAA：那一格放的是 token）⭐⭐⭐
                let merged = SourceVariables.mergeVars(
                    userJSON: variableText,
                    defaults: SourceVariables.defaultVars(for: source.bookSourceUrl))
                SourceVariables.setHostMap(merged, for: source.bookSourceUrl, jsLib: source.jsLib)
                varsSaved = true
            })
    }

    private var proxyHint: String {
        let hasSid = fqToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            || CookieJar.cookieString(for: "https://fanqienovel.com").contains("sessionid")
        if proxyBinding.wrappedValue == "本地" {
            return hasSid
                ? "✅ 已填番茄 sessionid → 本地模式能自己抓番茄详情页，目录最稳"
                : "⚠️ 本地模式要我们自己抓番茄详情页 → **需要番茄 sessionid**（上面填一个）"
        }
        return "云端 = 交给大灰狼服务器抓（它有缓存 ⇒ 缓存里没有的书会 0 章）"
    }

    private var varsBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("站方变量（线路 / 服务器 / token）")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.field)
            Text("⭐ Legado 的「源变量」：**一整串**。聚合源把服务器地址存这儿（默认线路不通时详情页会逐条试 8 条，很慢 ⇒ 把 server 改成一条通的线路）；token / 凭据也放这儿。")
                .font(.caption2).foregroundStyle(palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
            // ⭐⭐⭐ **用 LimitedTextEditor**（不是 TextEditor）
            //   真机崩溃日志：TextEditor 粘贴/赋值巨量文本 ⇒ CoreText 排版 10 秒 ⇒ watchdog 杀进程
            //   ⇒ 这里给 8K 上限（站方默认表正常只有 170 字符 ⇒ 够用）⭐
            LimitedTextEditor(text: $variableText, limit: 8_000) { projected in
                message = "站方变量 \(projected) 字符，太大了（上限 8000）⇒ 请只改 server 一项"
                failed = true
            }
                .frame(minHeight: 90)
                .scrollContentBackground(.hidden)
                .padding(8)
                // ⚠️ 这里用 `.regular` 磨砂档（等宽小字要看得清）；
                //    站方的邮箱/密码框用 `.clear` 通透档（栖阅同款）
                .background(palette.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(palette.separator, lineWidth: 0.5))
            // ⚠️ 空的时候**说清为什么空**（2026-10-24 真机：空框让人以为是 App 坏了）
            if variableText.isEmpty {
                Text("现在是空的 ⇒ 站方走它自己的默认表（Legado 语义）。点下面的「**测速并选最快线路**」会跑一次站方 jsLib，把默认变量和线路一起拉回来。")
                    .font(.caption2)
                    .foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Button {
                    let raw = variableText.trimmingCharacters(in: .whitespacesAndNewlines)
                    // ⚠️ 空 = 恢复默认（让站方用自己的兜底）
                    //    非空 = **合并站方默认变量**再存（只存一项会把
                    //    server/tab/sources/proxy 全丢掉 ⇒ 源被改坏）
                    if raw.isEmpty {
                        // ⚠️⭐ **清空不是「站方写的」** ⇒ 不许拿它当形态证据 ⭐⭐⭐
                        //   （否则清一次就把 map 形态的源误判成凭据形态 ⇒ 线路写不进去）⭐
                        SourceVariables.setVariable("", for: source.bookSourceUrl, origin: .app)
                    } else {
                        // ⚠️⭐ **不是 JSON 对象**（eg token 串）⇒ **原样存**
                        //   （合并会把 token 弄丢 ⇒ 站方拿不到凭据）⭐
                        let isJSONObject = (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) is [String: Any]
                        let merged = isJSONObject
                            ? SourceVariables.mergeVars(
                                userJSON: raw,
                                defaults: SourceVariables.defaultVars(for: source.bookSourceUrl))
                            : raw
                        if isJSONObject {
                            // ⭐⭐ 站方变量（Legado：getVariable() 读它）⭐
                            //   ⭐⭐⭐ 走 `setHostMap` ⇒ **凭据形态的源不许被塞 map** ⭐⭐⭐
                            SourceVariables.setHostMap(merged, for: source.bookSourceUrl, jsLib: source.jsLib)
                        } else {
                            // ⭐⭐⭐ **用户自己填的凭据**（token 串）⇒ 原样进站方变量 ⭐
                            //   ⇒ 而且它**就是证据**：这一格放的是凭据 ⇒ 凭据形态 ⭐
                            SourceVariables.setVariable(merged, for: source.bookSourceUrl, origin: .station)
                            // ⭐⭐⭐⭐⭐ **凭据双写**（2026-10-29 真机 401「目录 0 章」根因）
                            //   ⇒ **新版**站方源从**书源变量**的 `token` 项读凭据（`source.get('token')`）
                            //   ⇒ 只写站方变量 ⇒ 新版源读不到 ⇒ 请求头 `Bearer ` 空 ⇒ 401 ⭐⭐⭐
                            //   ⇒ 两套都写 ⇒ 新旧版站方源都能读到 ⭐
                            //   ⚠️ 必须在 setVariable **之后**（形态证据要先落盘 ⇒ 双写才知道该不该做）⭐
                            SourceVariables.mirrorCredentialToVars(merged, for: source.bookSourceUrl, jsLib: source.jsLib)
                        }
                    }
                    variableText = SourceVariables.variable(for: source.bookSourceUrl)
                variableText = SourceVariables.variable(for: source.bookSourceUrl)
                    varsSaved = true
                } label: {
                    Label(varsSaved ? "已保存" : "保存", systemImage: varsSaved ? "checkmark" : "square.and.arrow.down")
                        .font(.system(size: 13, weight: .medium))
                        .padding(.vertical, 8)
                        .padding(.horizontal, 12)
                }
                .buttonStyle(ChaiyueActionButtonStyle(tint: palette.field, background: palette.buttonFill))
                if !variableText.isEmpty {
                    Button {
                        variableText = ""
                        // ⚠️⭐ **清空不是「站方写的」** ⇒ 不许拿它当形态证据 ⭐⭐⭐
                        SourceVariables.setVariable("", for: source.bookSourceUrl, origin: .app)
                        varsSaved = true
                    } label: {
                        Text("清空（用默认线路）")
                            .font(.system(size: 13))
                            .padding(.vertical, 8)
                            .padding(.horizontal, 12)
                    }
                    .buttonStyle(ChaiyueActionButtonStyle(tint: palette.field, background: palette.buttonFill))
                }
            }
            // ── 本地 / 云端（站方的 proxy 变量）────────────────
            //  ⭐ 站方 JS 里 `if (url != "" && proxy == "本地")` 才会**自己去抓番茄详情页**，
            //    把 html 交给大灰狼服务器解析章节；
            //    「云端」= 让服务器自己抓（它有缓存 ⇒ 缓存没有的书就 0 章）。
            //  ⇒ 填了番茄 sessionid 就选「本地」，目录最稳 ✅
            HStack(spacing: 10) {
                Text("抓取方式").font(.system(size: 13))
                Picker("", selection: proxyBinding) {
                    Text("本地（我们自己抓番茄）").tag("本地")
                    Text("云端（服务器抓，有缓存）").tag("云端")
                }
                .pickerStyle(.menu)
                .labelsHidden()
                Spacer()
            }
            Text(proxyHint)
                .font(.caption2).foregroundStyle(palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
            // ── 线路测速：并发试所有站方线路，挑最快的一条写进变量 ──
            Button {
                probingHosts = true
                probeResult = ""
                Task { await probeLines() }
            } label: {
                Label(probingHosts ? "测速中…" : "测速并选最快线路", systemImage: "speedometer")
                    .font(.system(size: 13, weight: .medium))
            }
            .buttonStyle(ChaiyueActionButtonStyle(tint: palette.field, background: palette.buttonFill))
            .disabled(probingHosts)
            if !probeResult.isEmpty {
                Text(probeResult)
                    .font(.caption2)
                    .foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// 并发测速站方的所有线路 → 把最快的一条写进书源变量的 `server`
    ///
    /// ⚠️ 为什么需要（2026-10-21 真机）：`v5.langge.uk` 在用户网络里**直接超时**
    ///    ⇒ 站方详情页会**逐条试 8 条线路** ⇒ 详情页转圈一两分钟 ❗
    ///    ⇒ 一次并发测速（6 秒超时）→ 挑通的写进去 ⇒ 立刻恢复 ✅
    private func probeLines() async {
        defer { probingHosts = false }
        // ⭐ 顺便把站方默认变量拉回来（jsLib 的 getArguments 兜底表）
        //   ⇒ 「打开面板不再发网络请求」之后，这里是唯一的拉取入口
        //   ⇒ 拉不到就提示（引擎卡住 / 站方服务器不通）⇒ 用户一眼知道是哪边的问题 ⭐
        let defaults = await SourceService.shared.sourceDefaultVars(source: source)
        if !defaults.isEmpty {
            // ⭐⭐ 站方变量（Legado：getVariable() 读它）⇒ 线路/设置都在这儿 ⭐
            variableText = SourceVariables.variable(for: source.bookSourceUrl)
        }
        var hosts: [String] = (try? await SourceService.shared.sourceHosts(source: source)) ?? []
        // 兜底：当前变量里的 server 也一起测
        if let m = try? JSONSerialization.jsonObject(with: Data(variableText.utf8)) as? [String: Any],
           let sv = m["server"] as? String, !sv.isEmpty, !hosts.contains(sv) {
            hosts.insert(sv, at: 0)
        }
        guard !hosts.isEmpty else {
            probeResult = "没拿到站方的线路列表（jsLib 里没有 host 数组？）"
            return
        }
        let results = await LegadoCompat.pingHosts(hosts, timeout: 6)
        let ok = results.filter { ($0["ok"] as? Bool) == true }
        guard let best = ok.first, let host = best["host"] as? String else {
            // ⚠️ 不用嵌套引号的字符串插值（Swift 里 `\(r["host"])` 这种写法很容易被转义搞坏）
            let detail = results.map { r -> String in
                let h = r["host"] as? String ?? ""
                let good = (r["ok"] as? Bool) == true
                return h + (good ? " 通" : " 不通")
            }.joined(separator: "、")
            probeResult = "全部线路都不通：\(detail)"
            return
        }
        let ms = (best["ms"] as? Int) ?? -1
        // ⭐⭐ 写进**站方变量**的 server（站方 `getArguments(source.getVariable(),'server')` 读它）⭐
        var m = (try? JSONSerialization.jsonObject(with: Data(variableText.utf8)) as? [String: Any]) ?? [:]
        m["server"] = host
        if let d = try? JSONSerialization.data(withJSONObject: m),
           let t = String(data: d, encoding: .utf8) {
            variableText = t
        }
        let merged = SourceVariables.mergeVars(
            userJSON: variableText,
            defaults: SourceVariables.defaultVars(for: source.bookSourceUrl))
        // ⭐⭐⭐ 走 `setHostMap` ⇒ **凭据形态的源不许被塞 map**（✿UAA：那一格放的是 token）⭐⭐⭐
        SourceVariables.setHostMap(merged, for: source.bookSourceUrl, jsLib: source.jsLib)
        variableText = SourceVariables.variable(for: source.bookSourceUrl)
        varsSaved = true
        bestHost = host
        // ⚠️ 文案照抄栖阅的「检测当前服务器」卡片（用户点名喜欢这个 UX ✅）
        //   栖阅原文：【网络环境优良】<服务器> 解析时间：0s / 延迟低，推荐使用此接口
        let grade = ms <= 1500 ? "网络环境优良" : (ms <= 4000 ? "网络环境一般" : "网络环境较差")
        let tip = ms <= 1500 ? "延迟低，推荐使用此接口" : "延迟偏高，可点「测速」换一条"
        probeResult = "💗【\(grade)】\n\(host)\n解析时间：\(max(ms, 0))ms\n\(tip)"
        Toast.show("✅ 正在检测：\(host) 请稍等~")
    }


    // MARK: - 番茄 sessionid（手动兜底）

    /// 番茄 sessionid 手动输入框
    ///
    /// ⚠️ 为什么需要：发现页那句「您还未登陆番茄账号」是**大灰狼服务器**说的，
    ///    它靠请求头里的 `sessionid` 认人。那个 sessionid 来自**我们 App 自己的 cookie 罐**。
    ///    ⇒ **在 Safari 里登录番茄没用**（cookie 在 Safari 的罐里，App 读不到）
    ///    ⇒ 只有在 App 内置浏览器里登录才会进我们的罐
    ///    ⇒ 万一内置浏览器那条路不通，站方**本来就支持手动填**：
    ///       `source.getLoginInfoMap()['手动填写番茄token(可不填)']` → 这里给它入口 ✅
    private var fqTokenBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("番茄 sessionid（可选）")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.field)
            TextField("从 fanqienovel.com 复制 sessionid", text: $fqToken)
                .glassField()
                .font(.system(size: 13))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)
            // App 自己 cookie 罐里有没有番茄 sessionid
            let jarCookie = CookieJar.cookieString(for: "https://fanqienovel.com")
            let hasJar = jarCookie.contains("sessionid")
            Text(hasJar
                 ? "✅ App 的 cookie 罐里已有番茄 sessionid（内置浏览器登录成功）"
                 : "⚠️ App 的 cookie 罐里**没有**番茄 sessionid（在 Safari 登录的读不到）")
                .font(.caption2)
                .foregroundStyle(hasJar ? palette.secondary : Color.orange)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button {
                    let raw = fqToken.trimmingCharacters(in: .whitespacesAndNewlines)
                    // ① ⭐⭐⭐⭐⭐ **绝不再往 `loginHeader` 槽里写「Cookie: …」**（2026-11-24 真机真凶）⭐⭐⭐⭐⭐
                    //   ⇒ **站方的 token 也存在这个槽**（`source.putLoginHeader(token)`）⭐⭐⭐
                    //   ⇒ ⇒ 番茄兜底一写 ⇒ **站方的 token 被冲掉** ⇒ ⇒ 站方回「**Token 格式错误**」⭐⭐⭐
                    //   ⇒ ⇒ 而且新引擎（柴阅）只认 **JSON 形态**的 loginHeader ⇒
                    //      `"Cookie: …"` 形态**本来就注入不了请求头** ⇒ **纯破坏、零收益** ⭐⭐⭐
                    //   ⇒ 现在：番茄 sessionid 走**站方真正读的两条路** ⭐⭐⭐
                    //      ① `source.getLoginInfoMap()['手动填写番茄token(可不填)']`（站方 jsLib 直接读 ✅）
                    //      ② **真 cookie**（站方主路径就是 `cookie.getCookie('fanqienovel.com')` ✅）
                    // ② 站方自己读这个键（双保险，两边都能用）
                    //    ⚠️ 站方取值用正则 `/sessionid=[^;]+/` ⇒ **必须带 `sessionid=` 前缀**
                    //    只填裸值的话正则匹配不上 ⇒ fqssionid 为空 ⇒ 白填 ❗
                    let stationSide = raw.isEmpty ? "" :
                        (raw.contains("sessionid=") ? raw : "sessionid=" + raw)
                    SourceVariables.setLoginInfoValue(
                        "手动填写番茄token(可不填)", stationSide,
                        for: source.bookSourceUrl)
                    // ③ **再写一份成真 cookie**（站方主路径就是 cookie.getCookie('fanqienovel.com')）
                    if !raw.isEmpty { Self.writeFanqieCookie(raw) }
                    fqTokenSaved = !raw.isEmpty
                } label: {
                    Label(fqTokenSaved ? "已保存" : "保存", systemImage: fqTokenSaved ? "checkmark" : "square.and.arrow.down")
                        .font(.system(size: 13, weight: .medium))
                }
                .buttonStyle(ChaiyueActionButtonStyle(tint: palette.field, background: palette.buttonFill))
                .tint(palette.accent)
                Text("App 读不到 Safari 的 cookie；在 App 内置浏览器登录番茄最省事，这个是兜底")
                    .font(.caption2)
                    .foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .background(palette.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(palette.separator, lineWidth: 0.5))
    }


    private func autoFillFQSessionId() {
        let jar = CookieJar.cookieString(for: "https://fanqienovel.com")
        guard let sid = Self.extractSessionId(jar), !sid.isEmpty else { return }
        if fqToken != sid { fqToken = sid }
        SourceVariables.setLoginInfoValue("手动填写番茄token(可不填)", sid, for: source.bookSourceUrl)
        // ⭐⭐⭐⭐⭐ **绝不再往 `loginHeader` 槽里写「Cookie: sessionid=…」**（2026-11-24 真机真凶）⭐⭐⭐⭐⭐
        //   ⇒ **站方的 token 也在这个槽** ⇒ ⇒ 番茄这次写会把 token 冲掉 ⇒ ⇒ 「Token 格式错误」⭐⭐⭐
        //   ⇒ 番茄 sessionid 走**真 cookie**（站方主路径）+ loginInfo 键 ⇒ 两条路都通 ⭐⭐⭐
        Self.writeFanqieCookie(sid)
        fqTokenSaved = true
    }

    /// ⭐⭐⭐ **把番茄 sessionid 写成真 cookie**（站方主路径：`cookie.getCookie('fanqienovel.com')`）⭐⭐⭐
    ///
    /// ⚠️ 为什么要独立成一个函数：**两个入口**（手动保存 / 自动抓）都要写 ⇒ ⇒ 抽出来免得漏 ⭐⭐⭐
    private static func writeFanqieCookie(_ raw: String) {
        let sid = raw.contains("sessionid=")
            ? String(raw.dropFirst("sessionid=".count))
            : raw
        guard !sid.isEmpty else { return }
        if let c = HTTPCookie(properties: [
            .domain: "fanqienovel.com", .path: "/",
            .name: "sessionid", .value: sid,
            .expires: Date().addingTimeInterval(60 * 60 * 24 * 30)
        ]) {
            HTTPCookieStorage.shared.setCookie(c)
        }
    }

    /// 从 cookie 串里抠出 sessionid 的值
    private static func extractSessionId(_ cookieString: String) -> String? {
        for part in cookieString.split(separator: ";") {
            let kv = part.trimmingCharacters(in: .whitespaces)
            if kv.lowercased().hasPrefix("sessionid=") {
                let v = String(kv.dropFirst("sessionid=".count)).trimmingCharacters(in: .whitespaces)
                if !v.isEmpty { return v }
            }
        }
        return nil
    }

    var body: some View {
        // ⭐⭐⭐⭐⭐ **不铺不透明底** ⇒ 系统玻璃透出下面那一层（柴阅 `presentSheet` 就是这么干的）⭐⭐⭐⭐⭐
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("变量设置")
                    // ⚠️⭐⭐⭐ **不能用 `.serif(22)`**（2026-12-01 CI 实锤）⭐⭐⭐
                    //   ⇒ 那是柴阅模块里的 **internal** 扩展 ⇒ 宿主（另一个模块）**看不见**⭐⭐⭐
                    //   ⇒ CI 报「'serif' is inaccessible due to 'internal' protection level」⭐⭐⭐
                    //   ⇒ 正解：用系统字体的 serif 设计（=.system(design: .serif)）⇒ 观感一致 ⭐⭐⭐
                    .font(.system(size: 22, weight: .regular, design: .serif))
                    .foregroundStyle(palette.title)
                    .padding(.horizontal, 24)
                    .padding(.top, 24)
                    .padding(.bottom, 4)

                varsBox
                fqTokenBox

                if !message.isEmpty {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(failed ? Color.red : palette.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .task {
            variableText = SourceVariables.variable(for: source.bookSourceUrl)
        }
    }
}
