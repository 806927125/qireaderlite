import Foundation

/// **书籍变量** / 登录信息（Legado 的 `source.getVariable` / `putLoginInfo`）
///
/// 聚合源（🍅大灰狼这类）把「服务器地址 / 选中的来源 / 模式 / 音色」这些
/// 存在**书籍变量**里 —— Legado 里是挂在源上的一个 JSON 串：
///   `source.getVariable()` → 字符串，站方自己 `JSON.parse`
///   `source.setVariable(json)` → 整份替换
///
/// 这两个在 Legado 里是**同步** API，而轻阅的原生桥是异步的，
/// 所以做法是「原生侧读出来塞进 payload → 引擎侧同步读 → 改完回传落盘」。
///
/// ⭐⭐⭐⭐⭐ **注意（2026-11-30 更正）**：上面这段是**老引擎时代**的写法 ⭐⭐⭐⭐⭐
///   老引擎的 JS 桥（`QiReaderLite/Resources/engine/source-api.js`）**已随 build331 物理删除**
///   ⇒ ⇒ **现在的实现**是：
///   · 站方 JS 的 `source.getVariable()` / `setVariable()` / `put(k,v)` / `get(k)`
///     ⇒ **柴阅引擎的 Swift 原生实现**（`ChaiyueEngine/JS/JSObjects.swift` 的 `JSSource`）⭐⭐⭐
///   · 柴阅把状态写进 `KeyValueStore`（键 `cache_sourceVariable_*` / `cache_v_*` / `cache_userInfo_*`）
///   · 本文件（UserDefaults 的 `sourcevariable.` / `sourcevars.` / `sourcelogin.` 三槽）
///     是**宿主侧的仓**，通过 **`ChaiyueRuntime.readSlot/writeSlot`** 那层适配挂到柴阅的 store 上 ⭐⭐⭐
///   ⇒ ⇒ 权威的映射规则在 `ChaiyueEngine/Compat/ChaiyueStoreMapping.swift`（**纯逻辑 ⇒ 门禁真跑验**）
///   ⇒ 门禁：`test/station-capability-audit.test.js`（含行为级探针 + 宿主 Slot 覆盖完备性）⭐⭐⭐
///
/// 按 `bookSourceUrl` 存 —— 一个源一份，互不串台。
enum SourceVariables {
    private static let varsPrefix = "sourcevars."
    /// ⭐⭐⭐⭐⭐ **书源变量【每项一个键】**（2026-12-03 · 存储形态统一到柴阅）⭐⭐⭐⭐⭐
    ///   键 = `sourcevars.item.<源URL>.<项名>` ⇒ **项名里有点/下划线都不怕**（按前缀枚举 ⇒ 不解析分隔符）⭐⭐⭐
    ///   ⇒ ⚠️ **为什么不再存「一整份 JSON map」**：
    ///     一整份 ⇒ 任何一次「整份写穿」都会把别的项一起盖掉 ⇒ 并发 op / 旧快照 ⇒ **令牌时有时无**⭐⭐⭐
    ///     每项一个键 ⇒ **互不影响** ⇒ 这类问题**结构上消失** ⭐⭐⭐⭐⭐
    /// ⭐⭐⭐⭐⭐ **书源变量的物理键 = 柴阅的键空间**（2026-12-03 · 「把轻阅自己的删掉，把柴阅的搬过来」）⭐⭐⭐⭐⭐
    ///   键 = `cache_v_<源URL>_<项名>` ⇒ **与柴阅的 `cache_v_` 完全同一套** ⇒ 轻阅不再是另一套存储 ⭐⭐⭐
    ///   ⚠️ 枚举用「已知 url 前缀」⇒ **项名含下划线也不怕**（不靠猜分隔符）⭐⭐⭐
    private static let itemVarsPrefix = "cache_v_"
    /// ⭐⭐⭐ **老键前缀**（build358 及更早：`sourcevars.item.`）⇒ 迁移用 ⭐⭐⭐
    private static let legacyItemVarsPrefix = "sourcevars.item."
    /// ⭐⭐⭐ **老的一整份 map**（最早的 `sourcevars.`）⇒ 迁移用 ⭐⭐⭐
    private static let legacyVarsPrefix = "sourcevars."
    /// ⭐⭐⭐ **已登记的源**（⇒ 枚举 item 键时反查源 URL 用 ⇒ 不用猜分隔符）⭐⭐⭐
    private static let knownVarsPrefix = "cache_known_"
    /// ⭐⭐⭐ **UserDefaults 的键名缓存**（全量枚举很慢 ⇒ 缓存一份 ⇒ 写时失效）⭐⭐⭐
    private static var defaultsKeyCache: [String]?
    /// ⭐⭐⭐⭐⭐ **登录信息的物理键 = 柴阅的键空间**（2026-12-03）⭐⭐⭐⭐⭐
    ///   键 = `cache_userInfo_<源URL>` ⇒ **物理层存【密文】**（与柴阅一致）⭐⭐⭐
    ///   ⚠️ **门面（UI）要明文** ⇒ 读时解密、写时加密 ⇒ **引擎侧由柴阅自己解密**（它本来就做）⭐⭐⭐
    private static let loginPrefix = "cache_userInfo_"
    /// ⭐⭐⭐ **老键前缀**（明文，迁移用）⭐⭐⭐
    private static let legacyLoginPrefix = "sourcelogin."

    /// ⭐⭐⭐⭐⭐ **书源变量槽的写锁**（读-改-写原子化 ⇒ 并发写不互相覆盖）⭐⭐⭐⭐⭐
    ///   ⇒ 2026-12-01 真机：「令牌/口令有时候在、有时候没了」⇒ 就是并发写覆盖 ⭐⭐⭐
    // ⚠️⚠️ **必须是【递归锁】**（2026-12-03）⭐⭐⭐：
    //   `setSourceVarItem` 持锁 ⇒ 调 `setItemValue` ⇒ 它要 `invalidateKeyCache` ⇒ 又要拿锁
    //   ⇒ 用 NSLock（**不可重入**）⇒ **自己等自己 ⇒ 死锁**（★ 症状：调用方永远卡住）⭐⭐⭐
    private static let varsLock = NSRecursiveLock()
    /// ⭐⭐⭐ **站方变量**（Legado `source.variable`）的键前缀 —— 与「书籍变量」**分开存** ⭐
    /// ⭐⭐⭐⭐⭐ **站方变量的物理键 = 柴阅的键空间**（2026-12-03）⭐⭐⭐⭐⭐
    ///   键 = `cache_sourceVariable_<源URL>` ⇒ 与柴阅 `cache_sourceVariable_` 同一套 ⭐⭐⭐
    private static let variablePrefix = "cache_sourceVariable_"
    /// ⭐⭐⭐ **老键前缀**（迁移用）⭐⭐⭐
    private static let legacyVariablePrefix = "sourcevariable."
    /// ⭐⭐⭐ **「站方变量是什么形态」的证据**（**站方自己写的**才算）
    ///
    /// ⚠️ **为什么需要它**（2026-10-27 真机「获取 token 不了」）：
    ///   判「这个源的站方变量是 map 形态还是凭据形态」光看**内容**不可靠 ——
    ///   **旧实现灌进去的污染本身也是一份 map**（`{"androidId":…}`）⇒ 看着像 map 形态 ⭐⭐⭐
    ///   ⇒ 只能看**证据**：**站方自己写过什么**（`setVariable(…)`）⇒ 它才是这个形态的源 ⭐
    ///   ⇒ 没这个证据 ⇒ 站方变量里那份 map 就是**宿主灌的污染** ⇒ 该清 ⭐⭐⭐
    ///
    /// ⚠️⚠️⚠️ **v2：键名带版本**（2026-10-27 真机复盘）：
    ///   v1（`sourcevariable.stationmap.`）的证据**会被自己污染** ⇒
    ///   **回传**（`__sourceVariable`）里那份 map（其实就是宿主灌的污染被原样弹回来）
    ///   ⇒ 被当成「站方自己写过 map」⇒ 证据**自证**⇒ 迁移永远不触发 ⇒ 真机上的污染清不掉 ⭐⭐⭐
    ///   ⇒ **v2 换键名** ⇒ 旧的那份**自证的证据直接作废**（不是去修它，是**不看它**）⭐
    private static let stationFormPrefix = "sourcevariable.stationform.v2."

    /// ⭐⭐⭐ **「站方的默认变量表已经取过了」的标记**
    ///
    /// ⚠️ **为什么不能只看「默认表空不空」**（2026-10-27 真机复盘）：
    ///   「默认表是空的」有两种完全不同的意思 ——
    ///     ① **取过了，站方确实没有默认表**（✿UAA：站方变量 = **凭据的位置**）⇒ 该清污染 ⭐
    ///     ② **还没取过**（大灰狼第一次进来）⇒ **还不知道** ⇒ **不许清**（会把大灰狼的合法 map 清掉）⭐⭐⭐
    ///   ⇒ 必须**另立一个标记**记「取过没」⇒ 两种情况才分得开 ⭐
    private static let defaultTableFetchedPrefix = "sourcevars.defaultfetched."

    // MARK: 书籍变量

    /// 读某个源的书籍变量（原始 JSON 串；没设置过 = 空串）
    static func vars(for sourceUrl: String) -> String {
        guard !sourceUrl.isEmpty else { return "" }
        migrateLegacyVarsIfNeeded(for: sourceUrl)
        let map = varsMap(for: sourceUrl)
        return map.isEmpty ? "" : varsJSON(map)
    }

    /// 写回某个源的书籍变量
    ///
    /// ⭐⭐⭐ **超长不许存**（2026-10-24 真机崩溃日志）
    ///   变量串是**回流**的（引擎回传的 `__sourceVars` ⇒ 存成用户变量 ⇒ 下次再喂回去）
    ///   ⇒ 一旦存进巨量文本就会**永久**拖垮：登录面板排版炸 + 每个 op 都背着它跑 ⭐⭐⭐
    ///   ⇒ 现在：**超 8K 直接拒收**（并回一份空 ⇒ 调用方能察觉）⭐
    static func setVars(_ value: String, for sourceUrl: String) {
        guard !sourceUrl.isEmpty else { return }
        // ⭐⭐⭐⭐⭐ **逐项写入（每项一个键）**（2026-12-03）⭐⭐⭐⭐⭐
        //   ⇒ 不再有一整份字符串 ⇒ **不会再「整份被盖掉 / 被截断」** ⇒ 令牌不会时有时无 ⭐⭐⭐⭐⭐
        //   ⇒ 语义仍等价于「整份替换」：**不在新 map 里的旧项要删掉** ⭐⭐⭐
        let map = SourceStateMerge.decodeStringMap(value)
        if map.isEmpty && value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            clearVars(for: sourceUrl)
            return
        }
        for (k, v) in map {
            // ⚠️ **单项**超长才拒收（★ 现在不会再「整份超长」了）⇒ 原值保留 ⭐⭐⭐
            guard SourceStateMerge.varsWriteAcceptable(incoming: v, limit: maxVarsLength) else {
                NSLog("[vars] 拒绝存超长变量项（\(v.count) 字符 > \(maxVarsLength)）· 原值保留 · \(sourceUrl)")
                continue
            }
            setItemValue(v, name: k, for: sourceUrl)
        }
        for name in itemNames(for: sourceUrl) where map[name] == nil {
            removeItemValue(name, for: sourceUrl)
        }
    }

    // MARK: - ⭐⭐⭐⭐⭐ 书源变量的【每项一键】存取（2026-12-03）⭐⭐⭐⭐⭐

    /// ⭐⭐⭐ 某个源的书源变量**项名**（按前缀枚举 ⇒ URL 里有点也不怕）⭐⭐⭐
    private static func itemNames(for sourceUrl: String) -> [String] {
        let prefix = itemVarsPrefix + sourceUrl + "_"
        return allDefaultsKeys().filter { $0.hasPrefix(prefix) }
            .map { String($0.dropFirst(prefix.count)) }
            .sorted()
    }

    /// ⭐⭐⭐ 写一项（空值 = 删掉这一项）⭐⭐⭐
    private static func setItemValue(_ value: String, name: String, for sourceUrl: String) {
        // ⚠️⚠️⚠️ **单项超长 ⇒ 拒收（★ 原值保留）**（2026-12-03 门禁实证：逐项写时漏了这层）⭐⭐⭐
        //   ⇒ build349 真机实证过的坑：超长内容（站方「📦 一键诊断包」）写进去 ⇒ 登录面板排版炸 ⭐⭐⭐
        //   ⇒ 以前是「整份清空」⇒ **把令牌/口令一起清掉**；现在**只拒收这一项** ⇒ 原值原样保留 ⭐⭐⭐
        guard SourceStateMerge.varsWriteAcceptable(incoming: value, limit: maxVarsLength) else {
            NSLog("[vars] 拒绝存超长变量项（\(value.count) 字符 > \(maxVarsLength)）· 原值保留 · \(sourceUrl)")
            return
        }
        let key = itemVarsPrefix + sourceUrl + "_" + name
        if value.isEmpty {
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            UserDefaults.standard.set(value, forKey: key)
        }
        registerSource(sourceUrl)
        // ⭐⭐⭐ build942：**键成员没变就不重建键缓存**（站方每个请求都回写 nhBxPage 等已有键
        //   ⇒ 以前每次都 invalidate ⇒ 下一次读又全量复制 UserDefaults ⇒ 主线程被 malloc 锁拖死）⭐
        noteKeyWritten(key, removed: value.isEmpty)
    }

    /// ⭐⭐⭐ 删一项⭐⭐⭐
    private static func removeItemValue(_ name: String, for sourceUrl: String) {
        let key = itemVarsPrefix + sourceUrl + "_" + name
        UserDefaults.standard.removeObject(forKey: key)
        noteKeyWritten(key, removed: true)
    }

    /// ⭐⭐⭐⭐⭐ **清掉某个源的全部书源变量**⭐⭐⭐
    private static func clearVars(for sourceUrl: String) {
        for name in itemNames(for: sourceUrl) { removeItemValue(name, for: sourceUrl) }
    }

    /// ⭐⭐⭐ 登记「这个源有状态」（⇒ 枚举时能反查源 URL）⭐⭐⭐
    private static func registerSource(_ sourceUrl: String) {
        guard !sourceUrl.isEmpty else { return }
        let key = knownVarsPrefix + sourceUrl
        UserDefaults.standard.set("1", forKey: key)
        noteKeyWritten(key)
    }

    /// ⭐⭐⭐ UserDefaults 的全部键（带缓存 ⇒ 不用每次都全量扫）⭐⭐⭐
    private static func allDefaultsKeys() -> [String] {
        varsLock.lock()
        defer { varsLock.unlock() }
        if let cached = defaultsKeyCache { return cached }
        let keys = Array(UserDefaults.standard.dictionaryRepresentation().keys)
        defaultsKeyCache = keys
        return keys
    }

    private static func invalidateKeyCache() {
        varsLock.lock()
        defaultsKeyCache = nil
        varsLock.unlock()
    }

    /// ⭐⭐⭐ build942：**缓存版键清单**（给引擎缓存枚举 / 筛选签名用 ⇒ 不再每次全量复制 UserDefaults）⭐
    static func cachedDefaultsKeys() -> [String] { allDefaultsKeys() }

    /// ⭐⭐⭐⭐⭐ build942：**键成员变化才重建键缓存**（2026-12-20「进发现页卡死」根因之一）⭐⭐⭐
    ///
    /// 背景：`dictionaryRepresentation()` 会把**全部键值**复制一份（NovelHub 场景下
    ///   explore.kinds 磁盘缓存 + 引擎缓存能攒到几 MB）⇒ 站方 JS 每调一次 `source.get` /
    ///   每回写一次临时变量都触发全量复制 ⇒ 工作线程 malloc 风暴 + UserDefaults 锁争用
    ///   ⇒ **主线程拿不到 malloc 锁 ⇒ UI 全冻 ⇒ 切后台瞬间被 watchdog 杀**（同 2026-10-24 机制）⭐
    /// ⇒ 规矩：**写已有键 / 删不存在的键 ⇒ 键集合没变 ⇒ 缓存照用**；只有成员真变了才重建 ⭐
    static func noteKeyWritten(_ key: String, removed: Bool = false) {
        varsLock.lock()
        if let keys = defaultsKeyCache {
            let known = keys.contains(key)
            if (removed && known) || (!removed && !known) { defaultsKeyCache = nil }
        }
        varsLock.unlock()
    }

    /// ⭐⭐⭐ build942：**一次性迁移守卫**（每个源每次启动只查一次老键）⭐⭐⭐
    ///   以前 `migrateLegacyVarsIfNeeded` 每次 `source.get` / `getVariable` 都跑
    ///   ⇒ 里面第②步**无条件** `dictionaryRepresentation()` 全量复制 ⇒ 大源场景每 op 几十上百次 ⭐
    ///   ⇒ 老键只有旧版本会写 ⇒ 本次启动查过一次就够了 ⇒ 守卫后零全量复制 ⭐
    private static var migratedSources: Set<String> = []

    /// 备份恢复等「外部灌入老键」的场景 ⇒ 守卫作废（下次读重新查一遍）⭐
    static func resetMigrationGuard() {
        varsLock.lock()
        migratedSources.removeAll()
        defaultsKeyCache = nil
        varsLock.unlock()
    }

    /// ⭐⭐⭐⭐⭐ **【一次性迁移】老的一整份 map ⇒ 每项一个键**（2026-12-03）⭐⭐⭐⭐⭐
    ///
    /// ⚠️ **为什么必须迁**：老键 `sourcevars.<url>` 存的是**一整份 JSON map**
    ///   ⇒ 不迁的话，站点方的令牌还躺在老键里 ⇒ 新逻辑读不到 ⇒ **等于把老用户的登录态弄丢** ⭐⭐⭐
    ///   ⇒ 迁完：**老用户不用重新登录** ⇒ 令牌变成「每项一键」⇒ 与柴阅形态一致 ⭐⭐⭐⭐⭐
    static func migrateLegacyVarsIfNeeded(for sourceUrl: String) {
        guard !sourceUrl.isEmpty else { return }
        // ⭐⭐⭐ build942：**每个源每次启动只查一次**（老键只有旧版本会写 ⇒ 查过就没有了）
        //   ⇒ 以前每次 source.get / getVariable 都全量复制 UserDefaults ⇒ 大源场景卡死主线程 ⭐
        varsLock.lock()
        let alreadyChecked = migratedSources.contains(sourceUrl)
        if !alreadyChecked { migratedSources.insert(sourceUrl) }
        varsLock.unlock()
        if alreadyChecked { return }
        // ① 最老的一整份 map（`sourcevars.<url>`）⇒ 拆成每项
        let legacyKey = legacyVarsPrefix + sourceUrl
        if let raw = UserDefaults.standard.string(forKey: legacyKey), !raw.isEmpty {
            let map = SourceStateMerge.decodeStringMap(raw)
            for (k, v) in map where !v.isEmpty {
                setItemValue(v, name: k, for: sourceUrl)
            }
            UserDefaults.standard.removeObject(forKey: legacyKey)
            NSLog("[变量] 已迁移到每项一键：\(sourceUrl)（\(map.count) 项）")
        }
        // ② build358 的每项一键（`sourcevars.item.<url>.<name>`）⇒ 搬进柴阅的键空间 ⭐⭐⭐
        let legacyItemPrefix = legacyItemVarsPrefix + sourceUrl + "."
        // ⚠️ **这里不能用键名缓存**（缓存是旧的 ⇒ 刚写的老键看不见 ⇒ 迁不了）⭐⭐⭐
        let legacyKeys = UserDefaults.standard.dictionaryRepresentation().keys
            .filter { $0.hasPrefix(legacyItemPrefix) }
        for key in legacyKeys {
            let name = String(key.dropFirst(legacyItemPrefix.count))
            if let v = UserDefaults.standard.string(forKey: key), !v.isEmpty {
                setItemValue(v, name: name, for: sourceUrl)
            }
            UserDefaults.standard.removeObject(forKey: key)
        }
        if !legacyKeys.isEmpty {
            NSLog("[变量] 已迁移到流光引擎键空间：\(sourceUrl)（\(legacyKeys.count) 项）")
        }
        // ③ 站方变量（老键 sourcevariable.<url> ⇒ 柴阅的 cache_sourceVariable_）⭐⭐⭐
        let legacyVarKey = legacyVariablePrefix + sourceUrl
        if let v = UserDefaults.standard.string(forKey: legacyVarKey), !v.isEmpty {
            // ⚠️⚠️ 只有新槽**空**才搬（2026-12-24：不然旧值会在每次启动把好值盖回去）⭐⭐⭐
            if (UserDefaults.standard.string(forKey: variablePrefix + sourceUrl) ?? "").isEmpty {
                UserDefaults.standard.set(v, forKey: variablePrefix + sourceUrl)
            }
            UserDefaults.standard.removeObject(forKey: legacyVarKey)
            NSLog("[变量] 站方变量已迁移到流光引擎键空间：\(sourceUrl)")
        }
        // ④ 登录信息（老键 sourcelogin.<url> 是**明文** ⇒ 加密后进柴阅的 cache_userInfo_）⭐⭐⭐
        let legacyLoginKey = legacyLoginPrefix + sourceUrl
        if let v = UserDefaults.standard.string(forKey: legacyLoginKey), !v.isEmpty {
            // ⚠️ 只有新槽空才搬（否则重启把 Keychain 里的好值盖回旧明文）⭐⭐⭐
            if (readLoginRaw(sourceUrl) ?? "").isEmpty {
                writeLoginRaw(loginInfoEncrypt(v), sourceUrl)
            }
            UserDefaults.standard.removeObject(forKey: legacyLoginKey)
            NSLog("[变量] 登录信息已迁移到流光引擎键空间（密文）：\(sourceUrl)")
        }
        // ⑤ 登录头（老键 sourceheader.<url> ⇒ 柴阅的 cache_loginHeader_）⭐⭐⭐
        let legacyHeaderKey = legacyHeaderPrefix + sourceUrl
        if let v = UserDefaults.standard.string(forKey: legacyHeaderKey), !v.isEmpty {
            // ⚠️ 只有新槽空才搬 ⭐⭐⭐
            if (UserDefaults.standard.string(forKey: headerPrefix + sourceUrl) ?? "").isEmpty {
                UserDefaults.standard.set(v, forKey: headerPrefix + sourceUrl)
            }
            UserDefaults.standard.removeObject(forKey: legacyHeaderKey)
            NSLog("[变量] 登录头已迁移到流光引擎键空间：\(sourceUrl)")
        }
        registerSource(sourceUrl)
        invalidateKeyCache()
    }

    // MARK: - ⭐⭐⭐ 站方变量（Legado `source.getVariable()` / `setVariable(str)`）

    /// ⭐⭐⭐ 读某个源的**站方变量**（Legado 语义：**一整串**，不是 map）
    ///
    /// ⚠️⚠️ **为什么必须跟「书籍变量」分开**（2026-10-27 实证）：
    ///   · Legado 是**两套**：`getVariable()/setVariable(str)` = **站方变量**（一串）
    ///     `get(key)/put(key,v)` = **书源变量**（map）⇒ **互不污染** ⭐
    ///   · 轻阅以前**混成一份** ⇒ 站方 `setVariable(token)` 会把 `put` 存的项**整份冲掉**
    ///     ⇒ 聚合源（UAA）把 token 塞进「书籍变量」⇒ 请求头 `Bearer {"androidId":"…"}`
    ///     ⇒ 服务端 **403「无效JWT」** ⇒ **永远拿不到 token** ⭐⭐⭐
    ///   · 混成一份还有第二个后果：聚合源改一次发现页筛选（`setVariable(JSON…)`）
    ///     ⇒ **解锁态被冲掉** ⭐
    ///
    /// ⭐ **迁移策略（懒迁移，零风险）**：站方变量**从空开始**（= Legado 的初始状态）
    ///   ⇒ 站方的 `getArguments('', 'server')` 会走**站方默认表**（Legado 行为）⇒
    ///   ⇒ 旧的「书籍变量」里那份 init 快照由站方自己重新 setVariable 写回来 ⇒ **自愈** ⭐
    static func variable(for sourceUrl: String) -> String {
        guard !sourceUrl.isEmpty else { return "" }
        migrateLegacyVarsIfNeeded(for: sourceUrl)
        // ⭐⭐⭐ **自愈**（2026-12-24）：旧 bug 压坏的站方变量（数组被压成字符串）★ 就删掉那几个键
        repairCorruptedStationVariableIfNeeded(sourceUrl)
        return UserDefaults.standard.string(forKey: variablePrefix + sourceUrl) ?? ""
    }

    /// ⭐⭐⭐⭐⭐ **修掉被旧 bug 压坏的站方变量**（2026-12-24）⭐⭐⭐⭐⭐
    ///
    /// ⚠️ 旧版 `mergeMapPreservingLocal` 走 `decodeStringMap` ⇒ 把**数组/对象**压成 Swift 描述串
    ///   （`["a","b"]` → `"(\n    \"a\",\n    \"b\"\n)"`）⭐⭐⭐
    ///   ⇒ 爱丽丝书屋的 `lines` / `urls` 成字符串 ⇒ 重启后 `ASW_ul()` 里 `o.lines[0].u` 是 `undefined`
    ///     ⇒ `ul = "undefined"` ⇒ `ajax("undefined/api/v1/categories")` ⇒ **分类 / 榜单 / 标签 全没了** ⭐⭐⭐
    /// ⇒ 这里检测：值是字符串且以 `(` 或 `[` 开头（Swift 数组/字典描述）⇒ **删掉这几个键**
    ///   ⇒ 站方 JS 的 `ASW_cfg()` / `ASW_ul()` 自己会用 `ASW_DEF` 默认表重建 ⭐⭐⭐
    private static func repairCorruptedStationVariableIfNeeded(_ sourceUrl: String) {
        let raw = UserDefaults.standard.string(forKey: variablePrefix + sourceUrl) ?? ""
        guard !raw.isEmpty else { return }
        guard raw.contains(":\"(") || raw.contains(":\"[") else { return }
        let obj = SourceStateMerge.decodeAnyMap(raw)
        guard !obj.isEmpty else { return }
        var out = obj
        var dropped: [String] = []
        for (k, v) in obj {
            if let s = v as? String, s.hasPrefix("(") || s.hasPrefix("[") {
                out.removeValue(forKey: k)
                dropped.append(k)
            }
        }
        guard !dropped.isEmpty else { return }
        setVariable(jsonString(out), for: sourceUrl, origin: .app)
        engineLog("[变量] 修复被压坏的站方变量：删掉 \(dropped.joined(separator: ","))（旧 bug 把数组压成了字符串）· \(sourceUrl)")
    }

    /// 写回某个源的站方变量（引擎回传的 `__sourceVariable`）
    ///
    /// ⚠️ **同样不许超长**（跟书籍变量一个规矩 ⇒ 防「登录面板排版炸」那个老坑）
    ///
    /// ⭐⭐⭐ **origin = 「这份是谁写的」** ⇒ 判形态的**证据**只认站方写的 ⭐
    ///   · `.station` = **站方自己改的**（引擎回传且**值确实变了**）⇒ 算证据 ⭐
    ///   · `.app` = **宿主自己合成的**（线路表 / 面板 / 回传时值没变）⇒ **不算证据** ⭐
    static func setVariable(_ value: String, for sourceUrl: String, origin: Origin = .station) {
        guard !sourceUrl.isEmpty else { return }
        // ⚠️ 同上：**超长只拒收，原值保留**（★ 以前清空 ⇒ 会把凭据一起弄没）⭐⭐⭐
        guard SourceStateMerge.varsWriteAcceptable(incoming: value, limit: maxVarsLength) else {
            NSLog("[变量] 拒绝存超长站方变量（\(value.count) 字符 > \(maxVarsLength)）· 原值保留 · \(sourceUrl)")
            return
        }
        UserDefaults.standard.set(value, forKey: variablePrefix + sourceUrl)
        noteKeyWritten(variablePrefix + sourceUrl)
        // ⭐⭐⭐ **记下「这份是谁写的」** ⇒ 判形态要有证据（不能只看内容）⭐
        switch origin {
        case .station:
            // 站方自己写的 ⇒ 它写什么形态 ⇒ 这个源的站方变量就是那个形态 ⭐
            // ⚠️ **「map」证据是黏的**（站方写过 map ⇒ 这一格就是 map 形态）⭐
            //   ⇒ 凭据形态的写**不覆盖**已有的 map 证据（站方两种都写过 ⇒ 按 map 处理，
            //   ⇒ 而真正写进去时 `canWriteMapIntoVariable` 还会挡一次 ⭐⭐⭐）
            if isMapStyleVariable(value) {
                UserDefaults.standard.set(StationVarForm.map.rawValue,
                                          forKey: stationFormPrefix + sourceUrl)
                noteKeyWritten(stationFormPrefix + sourceUrl)
            } else if UserDefaults.standard.string(forKey: stationFormPrefix + sourceUrl)
                        != StationVarForm.map.rawValue {
                UserDefaults.standard.set(StationVarForm.credential.rawValue,
                                          forKey: stationFormPrefix + sourceUrl)
                noteKeyWritten(stationFormPrefix + sourceUrl)
            }
        case .app:
            // 宿主自己合成的（线路表）⇒ **不算证据**（它正是污染的来源）⭐
            break
        }
    }

    /// ⭐⭐⭐ **谁写的站方变量**
    enum Origin {
        /// 站方自己（`setVariable`）或用户在面板里改的 ⇒ **算证据** ⭐
        case station
        /// 宿主自己合成的（线路表 / 默认表）⇒ **不算证据** ⭐
        case app
    }

    /// ⭐⭐⭐ **这个源的站方变量是什么形态？**（**要证据**，不能只看内容）
    ///
    /// ⭐ **判据的顺序**（每一条都要有）：
    ///   ① **站方自己写过什么**（回传时**值确实变了**才算）⇒ 最硬的证据 ⭐⭐⭐
    ///      · 写过 map ⇒ **map 形态**（大灰狼 / 番茄 / NovelHub）
    ///      · 写过凭据（token 串）⇒ **凭据形态**（UAA）⭐⭐⭐
    ///   ② **站方自带默认变量表**（`getArguments('','')` 有东西）⇒ map（大灰狼）⭐
    ///   ③ **默认表取过了、且是空的** ⇒ **凭据形态**（UAA：这一格放的是 token）⭐⭐⭐
    ///   ④ 其余 ⇒ **unknown**（**不许动**：大灰狼第一次进来时默认表还没取到
    ///      ⇒ 那时候清一下就把它的合法 map 清掉了）⭐⭐⭐
    static func form(for sourceUrl: String, jsLib: String? = nil) -> StationVarForm {
        guard !sourceUrl.isEmpty else { return .unknown }
        // ① ⭐⭐⭐ **静态扫描站方 jsLib**（最硬的一级 ⇒ 装机第一次跑就能判出来）⭐⭐⭐
        let staticForm = StationVarFormScanner.form(jsLib: jsLib)
        if staticForm != .unknown { return staticForm }
        // ② 站方自己写过什么（证据：回传时值**确实变了**才算）
        if let raw = UserDefaults.standard.string(forKey: stationFormPrefix + sourceUrl) {
            if raw == StationVarForm.map.rawValue { return .map }
            if raw == StationVarForm.credential.rawValue { return .credential }
        }
        // ② 站方自带默认变量表 ⇒ 它把这格当 map 用（大灰狼）
        if !defaultVars(for: sourceUrl).isEmpty { return .map }
        // ③ 默认表取过了而且是空的 ⇒ 凭据形态（UAA）
        if defaultTableFetched(sourceUrl) { return .credential }
        // ④ 不知道 ⇒ 别动
        return .unknown
    }

    /// ⭐⭐⭐ **这个源的站方变量是不是「map 形态」？**（**要有证据**）
    ///
    /// ⚠️ 只在「**这一格能不能被宿主塞 map**」这个问题上用它 ⇒ 等价于 `form(for:) == .map`
    static func isStationMapStyle(_ sourceUrl: String) -> Bool {
        form(for: sourceUrl) == .map
    }

    /// ⭐⭐⭐ **宿主往站方变量里写一份 map**（发现页筛选 / 面板选线路）
    ///
    /// ⚠️⚠️ **凭据形态的源不许写 map**（✿UAA：这一格放的是 **token**）⭐⭐⭐
    ///   ⇒ 写了 ⇒ `Bearer {"androidId":"…"}` ⇒ 服务端 403「无效JWT」⇒ 「获取 token」永远失败 ⭐⭐⭐
    ///   ⇒ **书源变量**照写（那是宿主自己的变量表，跟站方变量是两套）⭐
    ///
    /// ⚠️ **形态还「不知道」的时候照写**（⇒ 宿主自己的功能得能用）
    ///   ⇒ 形态一旦判出来（默认表取过了）⇒ 下一轮就被拦住 / 被迁移清掉 ⭐
    /// ⭐⭐⭐⭐⭐ **站方要写的变量键**（通用：从站方 action 里解析出来）⭐⭐⭐
    ///
    /// ⚠️⚠️ **为什么不能硬编码键名**（用户原话：「筛选键我要通用啊，大灰狼不行」）⭐⭐⭐
    ///   · 🍒NovelHub 的 action 写的是 **`src`**（`c['src']=v`）⭐⭐⭐
    ///   · 🍅大灰狼的 action 是 **`show(infoMap['平台'],'find_source')`**（键名在第二个参数里）⭐⭐⭐
    ///   ⇒ **硬编码任何一个都会对另一个源失效** ⇒ 必须由调用方**从 action 解析**后传进来 ⭐⭐⭐
    static func setHostMap(_ value: String, for sourceUrl: String, jsLib: String? = nil,
                           stationKeys: [String] = [], stationValue: String? = nil) {
        setVars(value, for: sourceUrl)                                   // 书源变量：总是写 ⭐
        guard form(for: sourceUrl, jsLib: jsLib) != .credential else { return }  // ⭐ 凭据形态 ⇒ 不许写 map ⭐⭐⭐

        // ⭐⭐⭐⭐⭐ **站方变量改成【增量合并】（2026-11-21 真机「筛选键没用」实证）⭐⭐⭐
        //
        //   ⚠️⚠️⚠️ **以前是「整份覆盖」** ⇒ 每次筛选都把站方自己的变量**全冲掉** ⭐⭐⭐
        //     站方 exploreUrl 读的是 `source.getVariable()` 里的 `NH_D`：⭐⭐⭐
        //       `{"src":"全部","gender":"全部","status":"不限","sort":"最热","line":"自动",…}` ⭐⭐⭐
        //     ⇒ 整份覆盖成轻阅的 map ⇒ **`src`/`gender`/`status` 都没了** ⭐⭐⭐
        //     ⇒ 站方回落默认值 ⇒ **筛选看着「完全没反应」** ⭐⭐⭐
        //
        //   ⭐⭐⭐ **而且键名对不上**：轻阅抠出来的 paramKey 是 **`find_source`** ⭐⭐⭐
        //     ⇒ 但站方 exploreUrl 读的是 **`src`** ⇒ 光写 `find_source` **它根本不读** ⭐⭐⭐
        //     ⇒ 站方约定（真源 jsLib 原文）：`c['src']=v; c['find_source']=String(v); c['find_tab']='小说';` ⭐⭐⭐
        //     ⇒ **`find_source` 与 `src` 是同一个平台值的两个键名** ⇒ 写 `find_source` 时要**同步 `src`** ⭐⭐⭐
        //
        //   ⇒ 正解：**增量合并**（保留站方其它键）+ **`find_source` ⇒ 同步 `src`** ⭐⭐⭐
        var obj = varsJSONObject(value)

        // ⭐⭐⭐⭐⭐ **按【站方 action 解析出的键名】写站方变量**（通用！2026-11-21）⭐⭐⭐
        //   ⇒ `stationKeys` = 站方 action 里 `c['k']=…infoMap[…]…` 的那些 k ⭐⭐⭐
        //   ⇒ 用户的选中值写进这些键 ⇒ 站方 exploreUrl 读它们 ⇒ **立即生效** ⭐⭐⭐
        //   ⇒ ⚠️ 【**不覆盖**其它键】⇒ 站方的 `gender`/`status`/… 原样保留 ⭐⭐⭐
        if !stationKeys.isEmpty, let sv = stationValue, !sv.isEmpty {
            var patch: [String: Any] = [:]
            for k in stationKeys { patch[k] = sv }
            setStationVarMap(patch, for: sourceUrl)
        }

        // ⚠️⚠️⚠️ **这里不再有任何「硬编码键名」的兜底**（2026-11-21 用户反馈「大灰狼不行」）⭐⭐⭐
        //   ⇒ 之前有 `find_source ⇒ src` 那条 ⇒ 它只对 NovelHub 有效 ⇒ **大灰狼就被带坏了** ⭐⭐⭐
        //   ⇒ 现在：**键名一律由调用方从站方 action 里解析出来**（`stationKeys`）⇒ **通用** ⭐⭐⭐
        //   ⇒ 解析不出来时（action 里没有 `c['k']=`）⇒ 调用方用 `paramKey`（大灰狼的 `find_source`）⭐⭐⭐

        // ⚠️⚠️⚠️ **不要把整份 `obj` 合并进站方变量槽**（2026-11-21 实证）⭐⭐⭐
        //   `obj` = 「书源变量 map + **站方默认表**」⇒ 含**默认值**（如 `gender`/`status`）⭐⭐⭐
        //   ⇒ 整份合并 ⇒ 会把站方**自己当前的状态**覆盖成默认值 ⇒ 其它筛选被重置 ⭐⭐⭐
        //   ⇒ 站方变量槽**只写用户刚改的那几项**（上面的 `stationKeys`）⇒ 其余原样保留 ⭐⭐⭐
    }

    /// ⭐⭐⭐⭐⭐ **增量合并【站方变量】**（保留站方自己的键）⭐⭐⭐
    ///
    /// ⚠️⚠️ **为什么必须增量**（2026-11-21 真机实证）：
    ///   站方变量的结构是站方自己的 `NH_D`（`src`/`gender`/`status`/`sort`/`line`/…）⭐⭐⭐
    ///   ⇒ 宿主只要**改一项**（比如平台）⇒ **其余必须原样保留** ⭐⭐⭐
    ///   ⇒ 整份覆盖 ⇒ 站方每次都回落默认值 ⇒ **筛选全乱** ⭐⭐⭐
    static func setStationVarMap(_ obj: [String: Any], for sourceUrl: String) {
        guard !sourceUrl.isEmpty else { return }
        // ==== MUST MERGE INCREMENTALLY (2026-12-05 regression fix) ====
        //   This line used to be `var cur = [String: Any]()` (whole-value overwrite)
        //   => the station's own gender/status/sort/line were all wiped
        //   => the station fell back to its defaults
        //   => real-device symptom == the 2026-11-21 filter-looks-dead bug
        //   Gate: test/filter-var-roundtrip.test.js (real run + mutation control)
        //   Note: when the station variable is a credential string (not a map),
        //   stationVarObject returns empty => merged result == the patch only
        //   => a token never gets clobbered by a map.
        var cur = stationVarObject(for: sourceUrl)
        for (k, v) in obj { cur[k] = v }
        let merged = jsonString(cur)
        // ⚠️ 长度上限保护（与 setVariable 一致 ⇒ 超长拒收）
        guard merged.count <= maxVarsLength else {
            NSLog("[变量] 站方变量合并后超长（\(merged.count) 字符）⇒ 拒收（\(sourceUrl)）")
            return
        }
        setVariable(merged, for: sourceUrl, origin: .app)   // 宿主写的 ⇒ **不算证据** ⭐
    }

    /// ⭐⭐⭐ **读【站方变量】的 JSON 对象**（不是字符串 ⇒ 便于增量合并）⭐⭐⭐
    static func stationVarObject(for sourceUrl: String) -> [String: Any] {
        guard !sourceUrl.isEmpty else { return [:] }
        guard let raw = UserDefaults.standard.string(forKey: variablePrefix + sourceUrl),
              let d = raw.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [:] }
        return o
    }

    /// ⭐⭐⭐⭐⭐ **当前线路**（**柴阅口径**）⭐⭐⭐⭐⭐
    ///
    /// ⚠️⚠️ **照搬柴阅的 `WolfCenter.base(for:environment:)`**（2026-11-30 上游源码实证）⭐⭐⭐⭐⭐
    ///   柴阅读的是【**站方变量**】（`sourceVariable_`）里的 `server` 项 ⇒ 那是**站方自己写的**线路 ⭐⭐⭐
    ///   ⇒ 而轻阅原先读的是【**书源变量**】（`sourcevars.`）⇒ **读的不是站方写的那一份** ⭐⭐⭐
    ///   ⇒ （目前因为 `setLineVars` 是**双写**的 ⇒ 两边内容常常一样 ⇒ 看不出问题）
    ///   ⇒ 但**站方自己改了站方变量**（`source.put`/setVariable）而宿主没同步时 ⇒ 轻阅读到的是**过期的线路** ⭐⭐⭐
    ///   ⇒ ⇒ **对齐柴阅**：站方变量优先、书源变量兜底 ⭐⭐⭐⭐⭐
    static func currentLine(for sourceUrl: String) -> String {
        // ① 站方变量（柴阅的权威口径 ⇒ 站方自己写的那份）
        if let sv = stationVarObject(for: sourceUrl)["server"] as? String {
            let t = sv.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { return t }
        }
        // ② 兜底：书源变量（`setLineVars` 双写 ⇒ 通常与①一致）
        if let sv = varsMap(for: sourceUrl)["server"] {
            let t = sv.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { return t }
        }
        return ""
    }

    /// ⭐⭐⭐ **把 JSON 串解析成字典**（容错 ⇒ 解析不了就当空）⭐⭐⭐
    static func varsJSONObject(_ raw: String) -> [String: Any] {
        guard let d = raw.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [:] }
        return o
    }

    /// ⭐⭐⭐ **字典 ⇒ JSON 串**⭐⭐⭐
    static func jsonString(_ obj: [String: Any]) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: obj),
              let s = String(data: d, encoding: .utf8) else { return "{}" }
        return s
    }

    /// ⭐⭐⭐ **站方变量该往引擎里灌什么**（顺带做**存量污染的迁移**）⭐⭐⭐
    ///
    /// ⚠️⚠️ **为什么迁移必须在这里做**（2026-10-27 真机复盘）：
    ///   以前迁移写在 `setLineVars`（**选线**那条链）⇒
    ///   ⇒ **✿UAA 压根没有线路**（jsLib 里没有 `host` 数组）⇒ **那条链永远走不到**
    ///   ⇒ ⇒ 真机上的污染（`{"androidId":…}`）**永远清不掉** ⇒ `Bearer {"androidId":…}`
    ///   ⇒ 服务端 403「无效JWT」⇒ 「获取 token」永远失败 ⭐⭐⭐
    ///   ⇒ **每个 op 都要灌站方变量** ⇒ 迁移放这儿 ⇒ 一定会走到 ⭐
    ///
    /// - 判据：**凭据形态 + 这一格现在躺着一个 map** ⇒ 那是**宿主灌的污染** ⇒ 清掉 ⭐⭐⭐
    ///   （map 形态的源**不清**：那是站方自己的 map ⇒ 清了就把大灰狼的线路弄没了 ⭐）
    static func stationVariableToSeed(for sourceUrl: String, jsLib: String? = nil) -> String {
        let current = variable(for: sourceUrl)
        // ⭐⭐⭐ **诊断**（2026-10-27 真机：污染还在 ⇒ 先量出来，别猜）⭐
        //   一次跑就能定位：槽里是什么 / 形态判成什么 / 为什么没清 ⭐
        let f = form(for: sourceUrl, jsLib: jsLib)
        let isMap = isMapStyleVariable(current)
        engineLog("[变量] 槽=\(current.prefix(50)) 形态=\(f.rawValue) jsLib=\(jsLib?.count ?? -1) 字 取过默认表=\(defaultTableFetched(sourceUrl)) 是map=\(isMap)")
        guard !current.isEmpty else { return "" }
        // ⭐⭐⭐⭐⭐ **结构性判据**：**站方从没写过这一格**（没有 v2 证据）
        //   ⇒ 这一格里的东西**只可能是宿主灌的**（旧的 setVariableAndVars / 选线写回）⭐⭐⭐
        //   ⇒ 哪怕静态扫描判不出形态（老源 / jsLib 丢了）⇒ **该清还是清** ⭐⭐⭐
        //   ⇒ 反过来：站方自己写过 map（大灰狼的线路表）⇒ 有证据 ⇒ **不清** ⭐⭐⭐
        let stationWroteIt = UserDefaults.standard.string(forKey: stationFormPrefix + sourceUrl) != nil
        let isHostPollution = !stationWroteIt
        guard isMap, (f == .credential || (f == .unknown && isHostPollution)) else {
            engineLog("[变量] 迁移=没清（形态=\(f.rawValue) 站方写过=\(stationWroteIt) 是map=\(isMap)）")
            // ⭐⭐⭐⭐⭐⭐⭐ **读时自愈 → 改成【凭据落源变量】通则**（2026-12-03）⭐⭐⭐⭐⭐⭐⭐
            //   ⇒ 以前**只在「站方变量是标量」时**补写 ⇒ **只有那一种源能用**（✿UAA）⭐⭐⭐
            //   ⇒ 别的源（站方变量是 map / 读的是 `nhUaaToken` 这类自定义键）**走不到这条** ⇒ 令牌没进源变量
            //     ⇒ **重启后掉登录** ⭐⭐⭐⭐⭐
            //   ⇒ 2026-12-03：书源变量已改成「每项一键」⇒ 站方 put 的令牌**天然就在源变量里**⭐⭐⭐
            //   ⇒ 但**仍要补写**这两种情况（站方把令牌放在别处）：
            //     ① 站方变量是**标量**（✿UAA：那一格就是 token，而它读 source.get('token')）⭐⭐⭐
            //     ② 令牌在**登录信息**里（走 loginInfo 的源）⭐⭐⭐
            //   ⇒ 2026-12-03 起**不再补写**：站方 put 的令牌**本来就在源变量里**（每项一键）⭐⭐⭐
            //     （审计证据：✿UAA 是 put('token')/get('token') ⇒ 不需要补写；补写是给「两套存储」兜底的）⭐⭐⭐
            return current
        }
        engineLog("[变量] 迁移=清了（形态=\(f.rawValue) 站方写过=\(stationWroteIt) ⇒ 宿主灌的 map）")
        setVariable("", for: sourceUrl, origin: .app)
        return ""
    }

    /// ⭐⭐⭐ **同时写「站方变量」+「书源变量」**
    ///
    /// ⚠️ **什么时候用**：站方用 `setVariable(...)` 存的东西（线路 / 发现页筛选 / 设置）
    ///   ⇒ 按 Legado 语义那是**站方变量** ⇒ 宿主必须写进站方变量槽位 ⭐
    ///   ⇒ 同时**镜像一份**进书源变量（兼容仍读 map 的老站方 / 老宿主）⭐
    ///
    /// ⚠️⚠️ **只给「站方自己写的值」用**（回传 / 站方筛选写回）
    ///   ⇒ **App 自己合成的 map（线路 / 默认表）必须走 `setLineVars`** ⭐⭐⭐
    static func setVariableAndVars(_ value: String, for sourceUrl: String) {
        setVariable(value, for: sourceUrl)
        setVars(value, for: sourceUrl)
    }

    // MARK: - ⭐⭐⭐ 「站方变量」的两种形态（map 形态 vs 凭据形态）

    /// ⭐⭐⭐ **当前站方变量能不能被一份 map 覆盖？**
    ///
    /// ⚠️⚠️ **站方变量是「一整串」⇒ 两种形态并存**（2026-10-27 真机实证）：
    ///   · **map 形态**（🍅大灰狼 / NovelHub）：
    ///     `getArguments(source.getVariable(), 'server')` ⇒ 站方变量里放的是
    ///     `{"server":…,"tab":…}` 这种 **JSON map** ⭐
    ///   · **凭据形态**（✿UAA四合一（知秋））：
    ///     `authorization: Bearer ${source.getVariable()}` ⇒ 站方变量里放的是
    ///     **token 那一串**（不是 JSON）⭐
    ///
    /// ⇒⇒ **App 把「书籍变量 / 线路表」写进站方变量 ⇒ 凭据形态的源直接被毁** ⭐⭐⭐
    ///   （UAA：站方变量变成 `{"androidId":"…"}` ⇒ 请求头 `Bearer {"androidId":"…"}`
    ///     ⇒ 服务端 **403「无效JWT」** ⇒ 「获取 token」永远失败 ⭐⭐⭐）
    ///
    /// - Returns: true = 当前站方变量**允许**被 map 覆盖
    static func canWriteMapIntoVariable(_ current: String) -> Bool {
        let t = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return true }                        // 还没写过 ⇒ 随便
        if let d = t.data(using: .utf8),
           let o = try? JSONSerialization.jsonObject(with: d),
           o is [String: Any] { return true }              // 本来就是 map 形态 ⇒ 允许
        return false                                       // 一串凭据（token）⇒ 不许被 map 覆盖 ⭐
    }

    /// ⭐⭐⭐ **当前站方变量是不是「map 形态」？**（不是空、且是合法 JSON object）
    ///
    /// ⚠️ **为什么要两个判据**（站方变量是「一整串」⇒ 两种形态并存）：
    ///   · **站方自带默认变量表**（`getArguments('','')` 有东西）⇒ 它把站方变量当 map 用
    ///     （🍅大灰狼：`getArguments(source.getVariable(),'server')`）⭐
    ///   · **站方变量里已经躺着一个 map** ⇒ 同上（站方自己写过 map）⭐
    ///   · 两条都不成立 ⇒ 它的站方变量是**凭据的位置**（✿UAA：token）⇒ **别塞 map** ⭐⭐⭐
    static func isMapStyleVariable(_ current: String) -> Bool {
        let t = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return false }
        guard let d = t.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: d),
              o is [String: Any] else { return false }
        return true
    }

    // MARK: - ⭐⭐⭐⭐⭐ 凭据双写（站方变量 ⇄ 书源变量的 `token` 项）

    /// ⭐⭐⭐ **读某个源的书源变量（map 形态）**
    ///
    /// ⚠️ 解析失败 ⇒ 返回**空 map**（不是原串）⇒ 调用方只当 map 用
    static func varsMap(for sourceUrl: String) -> [String: String] {
        guard !sourceUrl.isEmpty else { return [:] }
        migrateLegacyVarsIfNeeded(for: sourceUrl)
        let prefix = itemVarsPrefix + sourceUrl + "_"
        var out: [String: String] = [:]
        for key in allDefaultsKeys() where key.hasPrefix(prefix) {
            let name = String(key.dropFirst(prefix.count))
            guard let v = UserDefaults.standard.string(forKey: key), !v.isEmpty else { continue }
            out[name] = v
        }
        return out
    }

    /// ⭐⭐⭐⭐⭐ **柴阅引擎要用的补充接口**（2026-11-21 移植柴阅）⭐⭐⭐
    ///
    /// ⚠️⚠️ **为什么要加这几个**：柴阅的 `KeyValueStore` 需要
    ///   ① 读/写**书源变量 map 的单项**（轻阅存的是一个 JSON map ⇒ 要能按项读写）⭐⭐⭐
    ///   ② 读/写 **loginInfo 的 JSON 串**（UI 要明文 ⇒ 不能只给字典）⭐⭐⭐
    ///   ③ **枚举所有源 URL**（柴阅要枚举「全部书源变量」⇒ 需要源清单）⭐⭐⭐
    ///   ⇒ 这些都是**存储层的原语** ⇒ 放这里 ⇒ 槽名单一真相 ⇒ 不会有两份前缀常量 ⭐⭐⭐
    /// ⭐⭐⭐ **写书源变量 map 的单项**（保留其它项 ⇒ 不许整体覆盖）⭐⭐⭐
    static func setSourceVarItem(_ name: String, _ value: String, for sourceUrl: String) {
        guard !sourceUrl.isEmpty, !name.isEmpty else { return }
        // ⭐⭐⭐⭐⭐ **直接写【这一项】**（2026-12-03）⇒ 单键写天然原子 ⇒ **不需要锁** ⭐⭐⭐⭐⭐
        // ⚠️⚠️⚠️ **绝不许在这里拿 varsLock 包住写盘**（2026-12-20 build941 真机崩溃日志实锤的死锁环）：
        //   工作线程持 varsLock ⇒ UserDefaults.set **同步**发 didChange 通知
        //   ⇒ SwiftUI UserDefaultObserver 要拿 AttributeGraph 锁（主线程渲染正持有）；
        //   而主线程渲染 filterBar ⇒ FilterDTO.currentValue ⇒ vars() ⇒ migrate 要拿 varsLock
        //   ⇒ **互相等 ⇒ 永久冻死 ⇒ watchdog 0x8BADF00D**（application CPU 0% ⇒ 纯等待）⭐⭐⭐
        //   ⇒ 正解：写盘不在任何 varsLock 临界区里（noteKeyWritten 只在写完后短暂拿锁）⭐
        setItemValue(value, name: name, for: sourceUrl)
    }

    // MARK: - ⭐⭐⭐ 登录信息加解密（**闭包注入** ⇒ 门面不依赖引擎包 ⇒ 沙盒门禁能单文件编）⭐⭐⭐
    ///   · 物理层存**密文**（与柴阅一致）⇒ 门面给 UI **明文** ⇒ 这里负责转换 ⭐⭐⭐
    ///   · 默认**透传**（沙盒 / 无 JSC 时无加解密）⇒ 由 `ChaiyueRuntime.bootstrap()` 注入真实现 ⭐⭐⭐
    ///   · ⚠️ **引擎侧不加解密**：柴阅的 `SourceState.loginInfo` 自己就做（存密文、返回明文）⭐⭐⭐
    static var loginInfoEncrypt: (String) -> String = { $0 }
    static var loginInfoDecrypt: (String) -> String = { $0 }

    // MARK: - ⭐⭐⭐⭐⭐ **loginInfo 槽形态归一**（2026-12-17 · build905「Token 那栏会掉」真凶）⭐⭐⭐⭐⭐
    //
    // ⚠️⚠️⚠️ **根因链（真机实证）**：物理槽历史上被三条路径写成**三种形态**⭐⭐⭐
    //   ① `setLoginInfoJSON` ⇒ 加密一次（**单密文** = 柴阅规范形态）⭐⭐⭐
    //   ② 旧 `setLoginInfoValue` ⇒ **直写明文 JSON**（没走加密）⭐⭐⭐
    //   ③ 旧 `readSlot(.loginInfo)` 给引擎的是**明文** ⇒ 柴阅 `SourceState.loginInfo`
    //      再解一次失败 ⇒ nil ⇒ `loginInfoMap()` 派生 loginUi 默认值 `{Token:""}` 并**写回**
    //      ⇒ 引擎加密 + 门面再加密 ⇒ **双密文** ⇒ ⇒ **用户 Token 被空值覆盖** 💥⭐⭐⭐
    // ⇒ 正解：**物理层永远是【单密文】**（引擎自解、门面解一次给 UI）⭐⭐⭐
    //   ⇒ 读到明文/双密文 ⇒ **就地归一**（升级自愈 ⇒ 用户不用重登）⭐⭐⭐

    /// ⭐⭐⭐ **是不是明文登录 JSON**（`{` 开头且能解成 JSON ⇒ 明文；密文是 Base64 ⇒ 不会命中）⭐⭐⭐
    static func isPlainLoginJSON(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.hasPrefix("{"), let d = t.data(using: .utf8) else { return false }
        return (try? JSONSerialization.jsonObject(with: d)) != nil
    }

    /// ⭐⭐⭐ **把物理槽归一成【单密文】**（明文 ⇒ 加密一次；双密文 ⇒ 剥一层；单密文 ⇒ 不动）⭐⭐⭐
    static func normalizeLoginInfoIfNeeded(for sourceUrl: String) {
        guard !sourceUrl.isEmpty else { return }
        guard let stored = readLoginRaw(sourceUrl), !stored.isEmpty else { return }
        if isPlainLoginJSON(stored) {
            // 形态②：旧 setLoginInfoValue 直写的明文 ⇒ 补加密一次 ⭐⭐⭐
            writeLoginRaw(loginInfoEncrypt(stored), sourceUrl)
            return
        }
        let once = loginInfoDecrypt(stored)
        if isPlainLoginJSON(once) { return }   // 单密文 = 规范形态 ⇒ 不动（不反复重写）⭐⭐⭐
        let twice = loginInfoDecrypt(once)
        guard isPlainLoginJSON(twice) else { return }  // 解不出 ⇒ 不是认识的形态 ⇒ 保守不动 ⭐⭐⭐
        // 形态③：双密文 ⇒ 剥到明文再加密一次（★ 用户已填的 Token 若还在里面 ⇒ 就地救回）⭐⭐⭐
        writeLoginRaw(loginInfoEncrypt(twice), sourceUrl)
        engineLog("[变量] 登录信息槽已归一为单密文（双密文自愈）· \(sourceUrl)")
    }

    /// ⭐⭐⭐⭐⭐ **表单值回灌登录信息**（2026-12-17 · build906「Token 栏重启仍丢」真凶）⭐⭐⭐⭐⭐
    ///
    /// ⚠️⚠️⚠️ **真机实证（qimo 源 · build905 面板诊断）**：
    ///   `槽位：登录信息 2 项 · 表单值 1 项`，但 Token 栏空、站方回「非法请求，请先登录」⭐⭐⭐
    ///   ⇒ 用户填的 Token 落在 **sourceform 槽**（表单值），而引擎读的 **loginInfo 槽**里
    ///     Token 是**空**（被 loginUi 非按钮行的默认值派生 `{Token:""}` 盖掉）⭐⭐⭐
    ///   ⇒ qimo 的 header `source.getLoginInfoMap().get('Token')` 读到空 ⇒ 不带 Authorization
    ///     ⇒ 详情/目录全失败（「内容不可空」/「BookId 解构 null」）⭐⭐⭐
    /// ⇒ 正解：**读 loginInfo 时，把 sourceform 里非空、而 loginInfo 里空/缺的键回灌进去**⭐⭐⭐
    ///   ⇒ 只补【空键】（绝不覆盖引擎已有的非空值 ⇒ 站方自己写的 token/uid 不动）⭐⭐⭐
    ///   ⇒ 用户填过的 Token 永远能被引擎读到 ⇒ 重启也不丢（sourceform 是明文持久槽）⭐⭐⭐
    static func backfillLoginFormIntoLoginInfo(for sourceUrl: String) {
        guard !sourceUrl.isEmpty else { return }
        let form = loginFormValues(for: sourceUrl)
        guard !form.isEmpty else { return }
        let stored = readLoginRaw(sourceUrl) ?? ""
        let plain = stored.isEmpty ? "" : loginInfoDecrypt(stored)
        var map: [String: String] = [:]
        if let d = plain.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: d) as? [String: String] { map = obj }
        var changed = false
        for (k, v) in form where !k.isEmpty && !v.isEmpty {
            if (map[k] ?? "").isEmpty { map[k] = v; changed = true }
        }
        guard changed else { return }
        guard let d = try? JSONSerialization.data(withJSONObject: map),
              let json = String(data: d, encoding: .utf8) else { return }
        writeLoginRaw(loginInfoEncrypt(json), sourceUrl)
        engineLog("[变量] 登录信息回灌表单值（Token 等空键自愈）· \(sourceUrl)")
    }

    /// ⭐⭐⭐ **读物理槽的【原始单密文】**（给引擎 ⇒ 柴阅 `SourceState.loginInfo` 自己解）⭐⭐⭐
    ///   ⚠️ 绝不能给引擎明文 ⇒ 它再解失败 ⇒ 派生默认值写回 ⇒ Token 被空值覆盖（见上）⭐⭐⭐
    static func loginInfoStored(for sourceUrl: String) -> String {
        guard !sourceUrl.isEmpty else { return "" }
        migrateLegacyVarsIfNeeded(for: sourceUrl)
        normalizeLoginInfoIfNeeded(for: sourceUrl)
        backfillLoginFormIntoLoginInfo(for: sourceUrl)
        return readLoginRaw(sourceUrl) ?? ""
    }

    /// ⭐⭐⭐ **读 loginInfo 的 JSON 串**（UI/宿主要原文 ⇒ 不能只给字典）⭐⭐⭐
    static func loginInfoJSON(for sourceUrl: String) -> String {
        let stored = loginInfoStored(for: sourceUrl)
        guard !stored.isEmpty else { return "" }
        // ⭐⭐⭐ **物理层是密文 ⇒ 门面给 UI 明文**（引擎侧由柴阅自己解密 ⇒ 这里不能替它解）⭐⭐⭐
        return loginInfoDecrypt(stored)
    }

    /// ⭐⭐⭐ **所有已知源 URL**（从书源变量 / 站方变量 / 登录信息三个槽反查）⭐⭐⭐
    ///
    /// ⚠️ **只反查这三个槽**（UserDefaults 里没有「键清单」API ⇒ 只能反查）⭐⭐⭐
    ///   ⇒ 覆盖「有状态的源」⇒ 正是柴阅需要枚举的那些 ⇒ 够用 ⭐⭐⭐
    static func allSourceUrls() -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        // ⭐⭐⭐ **登记键**（sourcevars.known.<url>）⇒ 只靠「每项一键」反查源 URL 会有歧义 ⭐⭐⭐
        for (prefix, suffix) in [(varsPrefix, ""), (variablePrefix, ""), (loginPrefix, ""), (knownVarsPrefix, "")] {
            for key in allDefaultsKeys() {
                guard key.hasPrefix(prefix), key.hasSuffix(suffix) else { continue }
                // ⚠️ 排除「不是源 URL 的键」：站方默认表 / 默认表已取标记 / 每项一键的项 ⭐⭐⭐
                if key.hasPrefix(defaultVarsPrefix) || key.hasPrefix(defaultTableFetchedPrefix) { continue }
                if key.hasPrefix(itemVarsPrefix) { continue }
                let url = String(key.dropFirst(prefix.count).dropLast(suffix.count))
                guard !url.isEmpty, !seen.contains(url) else { continue }
                seen.insert(url)
                out.append(url)
            }
        }
        // ⭐⭐⭐ **Keychain 索引**（2026-07 · 登录信息搬 Keychain 后 ⇒ UserDefaults 里没键了 ⇒ 要靠索引补回来）⭐⭐⭐
        for account in LoginKeychain.index() {
            let url = String(account.dropFirst(loginPrefix.count))
            guard !url.isEmpty, !seen.contains(url) else { continue }
            seen.insert(url)
            out.append(url)
        }
        return out
    }

    /// ⭐⭐⭐ **把 map 序列化回书源变量串**
    static func varsJSON(_ m: [String: String]) -> String {
        guard !m.isEmpty else { return "" }
        // ⭐⭐⭐⭐⭐ **按键排序**（2026-12-03）⇒ **键序稳定** ⇒ 同样内容 ⇒ 逐字同样的串 ⭐⭐⭐
        //   ⇒ 以前 JSON 对象的键序不稳 ⇒ 截断时切掉的键**随机不同** ⇒ 令牌时有时无 ⭐⭐⭐
        let ordered = m.keys.sorted().reduce(into: [String: String]()) { acc, k in acc[k] = m[k]! }
        guard let d = try? JSONSerialization.data(withJSONObject: ordered),
              let s = String(data: d, encoding: .utf8) else { return "" }
        return s
    }

    /// ⭐⭐⭐ **线路 / 默认表写回**：**书源变量**总是写；**站方变量**只给「map 形态」的源 ⭐
    ///
    /// - Parameters:
    ///   - merged: 合并后的变量串（站方默认表做底 + 测速/用户的改动）
    ///   - isMapStyle: 这个源的站方变量**是不是 map 形态**（调用方按 `form(for:)` 算好）
    ///     ⇒ **false 时不许把 map 塞进站方变量**（凭据形态的源：站方变量 = token）⭐⭐⭐
    static func setLineVars(_ merged: String, for sourceUrl: String, isMapStyle: Bool, jsLib: String? = nil) {
        setVars(merged, for: sourceUrl)                    // 书源变量：总是写 ⭐
        if isMapStyle {
            guard canWriteMapIntoVariable(variable(for: sourceUrl)) else { return }  // ⭐ 凭据形态 ⇒ 不许覆盖
            // ⭐⭐⭐⭐⭐ **合并，不是整份覆盖**（2026-12-24 真机：「登录后分类出来了，重启又没了」）⭐⭐⭐⭐⭐
            //   ⚠️ 以前直接 `setVariable(merged)`：merged 里只有 {"server":host}+站方默认表
            //     ⇒ 把站方自己写的动态 map（{tok, sourl, lines…} —— 登录 / 选站源都在里面）**整份换掉**
            //     ⇒ 重启后 source.getVariable() 没 tok/sourl ⇒ 分类 / 登录态全没 ⭐⭐⭐
            //   ⇒ 现在：**只动 server**（+ 补缺失的默认键），站方写的键一个不动 ⭐⭐⭐
            // ⚠️ 用 decodeAnyMap（**保留数组/对象**）⇒ decodeStringMap 会把 lines/urls 压成字符串 ⭐⭐⭐
            let curMap = SourceStateMerge.decodeAnyMap(variable(for: sourceUrl))
            let incMap = SourceStateMerge.decodeAnyMap(merged)
            var out = curMap
            for (k, v) in incMap where out[k] == nil { out[k] = v }   // 只补缺
            if let s = incMap["server"] as? String, !s.isEmpty { out["server"] = s }  // server 以测速结果为准
            setVariable(jsonString(out), for: sourceUrl, origin: .app)
            return
        }
        // ⭐⭐⭐⭐⭐ **迁移**：旧实现把「线路表」整份灌进了站方变量 ⇒ 对「凭据形态」的源那是**污染** ⭐⭐⭐
        //   （不清 ⇒ 站方变量里躺着一份 map ⇒ `Bearer {"androidId":"…"}`
        //     ⇒ 服务端 **403「无效JWT」** ⇒ 「获取 token」永远失败 ⭐⭐⭐）
        // ⇒ 判据：**形态 = 凭据**（不是「不是 map」！）⇒ **unknown 时不许清** ⭐⭐⭐
        //   （大灰狼第一次进来时默认表还没取到 ⇒ 那时候清一下就把它的合法 map 清掉了 ⭐）
        if form(for: sourceUrl, jsLib: jsLib) == .credential, isMapStyleVariable(variable(for: sourceUrl)) {
            setVariable("", for: sourceUrl, origin: .app)
        }
    }

    /// ⭐ **存量变量是不是超长了**（面板用它提示用户「你之前存了一份超大的变量」）
    static func varsTooLong(for sourceUrl: String) -> Bool {
        vars(for: sourceUrl).count > maxVarsLength
    }

    // MARK: - 站方默认变量（jsLib 的 getArguments 兜底）

    /// 站方的**默认变量表**（从 jsLib 的 `getArguments('', '')` 取）—— 缓存在本地
    ///
    /// ⭐ 为什么要有它：站方的 `getArguments` 只在变量串**解析失败**（空串）时
    /// 才给默认值；只要我们写入任何一项，��方就不再给默认 ⇒
    /// `tab / sources / source_type / proxy …` 全变 undefined ⇒ 源被改坏。
    /// ⇒ 写变量时用这张表**做底**，用户的改动盖在上面 ✅
    private static let defaultVarsPrefix = "sourcevars.default."

    static func defaultVars(for sourceUrl: String) -> [String: Any] {
        guard !sourceUrl.isEmpty else { return [:] }
        guard let raw = UserDefaults.standard.string(forKey: defaultVarsPrefix + sourceUrl),
              let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        return obj
    }

    static func setDefaultVars(_ value: [String: Any], for sourceUrl: String) {
        guard !sourceUrl.isEmpty else { return }
        guard let data = try? JSONSerialization.data(withJSONObject: value),
              let s = String(data: data, encoding: .utf8) else { return }
        UserDefaults.standard.set(s, forKey: defaultVarsPrefix + sourceUrl)
        noteKeyWritten(defaultVarsPrefix + sourceUrl)
        // ⭐⭐⭐ **记下「取过了」**（哪怕取回来是空的！）⭐
        //   「默认表是空的」有两种意思：① 取过了，站方确实没有 ② **还没取过**
        //   ⇒ 不记这个 ⇒ 分不清 ⇒ 会把大灰狼的合法 map 当污染清掉 ⭐⭐⭐
        UserDefaults.standard.set(true, forKey: defaultTableFetchedPrefix + sourceUrl)
        noteKeyWritten(defaultTableFetchedPrefix + sourceUrl)
    }

    /// ⭐⭐⭐ **站方的默认变量表**取过没有？（**取过但为空**也算取过 ⭐）
    static func defaultTableFetched(_ sourceUrl: String) -> Bool {
        guard !sourceUrl.isEmpty else { return false }
        return UserDefaults.standard.bool(forKey: defaultTableFetchedPrefix + sourceUrl)
    }

    /// **合并**：站方默认值（底）＋ 用户的改动（盖）
    ///
    /// - Parameters:
    ///   - userJSON: 用户/引擎存下来的变量串（可能是空串或非法 JSON）
    ///   - defaults: 站方默认变量表
    /// - Returns: 合并后的 JSON 串（可直接喂给 `source.getVariable()`）
    static func mergeVars(userJSON: String, defaults: [String: Any]) -> String {
        var merged = defaults
        if let data = userJSON.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for (k, v) in obj { merged[k] = v }
        }
        guard let data = try? JSONSerialization.data(withJSONObject: merged),
              let s = String(data: data, encoding: .utf8) else { return userJSON }
        return s
    }

    /// 该源**最终生效**的变量串（站方默认值 + 用户的改动）
    ///
    /// ⚠️ 这一串才是喂给引擎的 `__variables` —— 少了它，
    ///    站方 JS 拿不到 `server / tab / sources / proxy` ⇒ 行为跟安卓/栖阅不一致。
    static func effectiveVars(for sourceUrl: String) -> String {
        // ⭐⭐⭐ **长度上限**（2026-10-24 真机崩溃日志实证）
        //   变量是**回流**的：引擎回传的 `__sourceVars` 被存成「用户变量」⇒ 下次再当用户变量喂回去
        //   ⇒ 一旦某次把大段文本存进去（手滑粘了 158KB 的源 JSON 之类）⇒ **永久撑大**
        //   ⇒ 后果：① 登录面板的 TextEditor 排版巨量文本 ⇒ **10 秒排不完 ⇒ watchdog 杀进程**
        //        ② 每个 op 都背着它跑 ⇒ 发现页又慢又卡 ⭐⭐⭐
        //   ⇒ 现在：**超长的一律忽略**（只留前 8K）⇒ 老数据也不会再撑爆 ⭐
        // ⚠️⭐⭐⭐⭐⭐ **改成「先保用户变量」**（2026-12-01 真机实证）⭐⭐⭐⭐⭐
        //   ⇒ 以前是「合并后按【字符串】截断前 8K」⇒ **JSON 键顺序不稳定**
        //     ⇒ ⇒ 每次重建 JSON 切掉的键可能不同 ⇒ ⇒ 令牌**时有时无**（★ 概率性的真正来源）⭐⭐⭐⭐⭐
        //     ⇒ ⇒ 「重启后就没了」只是因为重启后第一次 op 重建了一次 JSON ⭐⭐⭐
        //   ⇒ 现在：**超长时先砍【站方默认表】**（可再生 ⇒ 零损失）⇒ ⇒ **用户变量一个都不丢** ⭐⭐⭐⭐⭐
        //     （默认表砍光还超长 ⇒ 那是用户变量自己异常大 ⇒ 才截它 ⇒ 且优先保「像凭据」的键）⭐⭐⭐
        return SourceStateMerge.mergeVarsPreservingUser(userJSON: vars(for: sourceUrl),
                                                         defaults: defaultVars(for: sourceUrl),
                                                         limit: Self.maxVarsLength)
    }

    /// **变量串的最大长度**（8K）—— 超了就当没有
    static let maxVarsLength = 8_000

    /// 清掉某个源的书籍变量（删源时用）
    ///
    /// ⚠️⭐⭐ **站方变量 / 默认表 / 登录头也要一起清**（2026-10-27 补）
    ///   ⇒ 以前只清了「书籍变量 + 登录信息」⇒ **站方变量（token！）留在盘上** ⭐
    ///   ⇒ 删源再导入同名源 ⇒ 拿到**上一次的 token** ⇒ 「登录态乱了」查不到原因 ⭐⭐⭐
    static func clear(for sourceUrl: String) {
        guard !sourceUrl.isEmpty else { return }
        clearVars(for: sourceUrl)                            // ⭐⭐⭐ 每项一键（2026-12-03）⭐⭐⭐
        UserDefaults.standard.removeObject(forKey: varsPrefix + sourceUrl)
        UserDefaults.standard.removeObject(forKey: knownVarsPrefix + sourceUrl)
        deleteLoginRaw(sourceUrl)
        UserDefaults.standard.removeObject(forKey: variablePrefix + sourceUrl)
        UserDefaults.standard.removeObject(forKey: stationFormPrefix + sourceUrl)
        UserDefaults.standard.removeObject(forKey: defaultVarsPrefix + sourceUrl)
        UserDefaults.standard.removeObject(forKey: defaultTableFetchedPrefix + sourceUrl)
        UserDefaults.standard.removeObject(forKey: headerPrefix + sourceUrl)
        invalidateKeyCache()
    }

    // MARK: 登录表单值（loginUi 的输入框）

    /// 登录面板填的值（邮箱/密码等）—— **按源存 UserDefaults**
    ///
    /// ⚠️ 为什么必须存（2026-10-21 用户反馈「账号密码重进登录页就没了」）：
    ///    登录面板的输入框原来只存在内存（@State）⇒ 关掉面板就没了 ❗
    ///    而登录动作要靠这些值（`result['邮箱']`）⇒ 用户每次都得重填。
    ///    ⚠️ 另外：**自签换了 bundle ID 就等于换了个 App** ⇒ UserDefaults 整个换容器
    ///    ⇒ 「覆盖更新后显示未登录」多半是这个，不是代码的锅 ✅
    private static let loginFormPrefix = "sourceform."

    static func loginFormValues(for sourceUrl: String) -> [String: String] {
        guard !sourceUrl.isEmpty else { return [:] }
        let raw = UserDefaults.standard.string(forKey: loginFormPrefix + sourceUrl) ?? ""
        guard let d = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: String] else { return [:] }
        return obj
    }

    static func setLoginFormValues(_ values: [String: String], for sourceUrl: String) {
        guard !sourceUrl.isEmpty else { return }
        let keep = values.filter { !$0.key.isEmpty && !$0.value.isEmpty }
        guard let d = try? JSONSerialization.data(withJSONObject: keep),
              let s = String(data: d, encoding: .utf8) else { return }
        UserDefaults.standard.set(s, forKey: loginFormPrefix + sourceUrl)
        noteKeyWritten(loginFormPrefix + sourceUrl)
        // ⭐⭐⭐⭐⭐ **同时合并进【登录信息】槽**（2026-11-21 真机「登录界面没按钮」实证）⭐⭐⭐
        //
        //   ⚠️⚠️ **为什么必须双写**：柴阅的 `resolveLoginRows` 把 **已保存的登录信息**绑成 JS 的 `result` ⭐⭐⭐
        //     ⇒ 站方的 `loginUi` 里读 `result['邮箱']` 拿的就是它 ⭐⭐⭐
        //     ⇒ 而柴阅读的是它的 **`userInfo_` 槽** ⇒ 经我们的 store 转换 ⇒ 落到**轻阅的 `sourcelogin.` 槽** ⭐⭐⭐
        //     ⇒ 只写 `sourceform.` 槽 ⇒ **柴阅看不到 ⇒ `result` 是空 ⇒ 站方表单/按钮逻辑跑不对** ⭐⭐⭐
        //   ⇒ 合并（不是覆盖）⇒ 站方自己写的其它登录信息**不丢** ⭐⭐⭐
        mergeLoginInfoValues(keep, for: sourceUrl)
    }

    /// ⭐⭐⭐⭐⭐ **把表单值【合并】进登录信息槽**（不覆盖站方的其它键）⭐⭐⭐
    ///
    /// ⚠️ **为什么是合并而不是覆盖**：站方的 `loginInfo` 里可能有它自己写的键（token/uid…）⭐⭐⭐
    ///   ⇒ 覆盖 ⇒ 那些键没了 ⇒ 登录态坏掉 ⭐⭐⭐
    // MARK: - ⭐⭐⭐⭐⭐⭐⭐⭐ **写穿时的【按键级保守合并】**（2026-12-01 · 登录态「概率性丢失」根因）⭐⭐⭐⭐⭐⭐⭐⭐
    //
    // ⚠️ **规则与理由全在 `SourceStateMerge.swift`**（纯逻辑 ⇒ 沙盒能编能跑 ⇒ 门禁能**真跑**）⭐⭐⭐⭐⭐
    //   ⇒ 这里只负责「读本地 / 写回本地」⭐⭐⭐

    // MARK: - 登录信息的物理存储（**Keychain 优先** · 2026-07 移植 Yuedu-reader）⭐⭐⭐

    /// ⭐⭐⭐⭐⭐ **读登录信息的物理值**（Keychain 优先 ⇒ 重启不丢）⭐⭐⭐⭐⭐
    ///
    /// ⚠️ 以前只在 UserDefaults ⇒ ① 写入是**异步**的（登录后被杀就丢）② 系统可能清掉它 ⭐⭐⭐
    ///   ⇒ 真机症状：「网页登录之后获取完 登录信息保存不了，尤其重启 App 之后」⭐⭐⭐
    /// ⇒ 现在：**Keychain 优先**；没有 ⇒ 读旧 UserDefaults ⇒ **透明迁移**（搬完删旧）⭐⭐⭐
    private static func readLoginRaw(_ sourceUrl: String) -> String? {
        guard !sourceUrl.isEmpty else { return nil }
        let account = loginPrefix + sourceUrl
        if let v = LoginKeychain.load(account: account), !v.isEmpty { return v }
        guard let old = UserDefaults.standard.string(forKey: account), !old.isEmpty else { return nil }
        if LoginKeychain.save(old, account: account) {
            // ⚠️ 只有【真 Keychain】才删旧的那份（沙盒兜底是同键 ⇒ 删了就丢）⭐⭐⭐
            if LoginKeychain.isRealStore { UserDefaults.standard.removeObject(forKey: account) }
            LoginKeychain.addToIndex(account)
            engineLog("[变量] 登录信息已迁移到 Keychain（重启不再丢）：\(sourceUrl)")
        }
        return old
    }

    /// ⭐⭐⭐⭐⭐ **写登录信息的物理值**（Keychain 优先；失败回落 UserDefaults）⭐⭐⭐⭐⭐
    private static func writeLoginRaw(_ value: String, _ sourceUrl: String) {
        guard !sourceUrl.isEmpty, !value.isEmpty else { return }
        let account = loginPrefix + sourceUrl
        if LoginKeychain.save(value, account: account) {
            // ⚠️ 只有【真 Keychain】才删旧的那份（沙盒兜底是同键 ⇒ 删了就丢）⭐⭐⭐
            if LoginKeychain.isRealStore { UserDefaults.standard.removeObject(forKey: account) }
            LoginKeychain.addToIndex(account)
        } else {
            UserDefaults.standard.set(value, forKey: account)   // 兜底（Keychain 不可用时）
        }
        invalidateKeyCache()
    }

    /// **删登录信息**（Keychain + UserDefaults 两处都删）
    private static func deleteLoginRaw(_ sourceUrl: String) {
        guard !sourceUrl.isEmpty else { return }
        let account = loginPrefix + sourceUrl
        LoginKeychain.delete(account: account)
        LoginKeychain.removeFromIndex(account)
        UserDefaults.standard.removeObject(forKey: account)
    }

    /// ⭐⭐⭐⭐⭐ **写穿登录信息时用（不是整份覆盖）** ⭐⭐⭐⭐⭐
    static func mergeLoginInfoJSON(_ json: String, for sourceUrl: String) {
        guard !sourceUrl.isEmpty else { return }
        let cur = loginInfo(for: sourceUrl)
        // ⚠️⚠️⚠️ 引擎那份**整个是空** ⇒ ⇒ **不动本地**（2026-12-01 真机实证后改判）⭐⭐⭐
        //   ⇒ 用户报：「UAA 的口令获取，App 一重启登录口令就没了」⭐⭐⭐
        //   ⇒ 「整份空」分不清是【站方 logout】还是【引擎这次没读到】⇒ ⇒ 保守：保留本地 ⭐⭐⭐
        //   ⇒ 代价：整份 logout 不生效（单键置空仍生效）⇒ 彻底解决靠引擎侧增量 ⭐⭐⭐
        // ⭐⭐⭐⭐⭐ **柴阅语义：整份写穿**（2026-12-03）⇒ 站方换令牌 / logout **立刻生效** ⭐⭐⭐
        //   ⚠️ 整份空 ⇒ 也照写（= 站方 logout）⇒ 不再「保留本地」⭐⭐⭐
        setLoginInfoJSON(json.isEmpty ? "{}" : json, for: sourceUrl)
    }

    /// ⭐⭐⭐⭐⭐ **写穿站方变量时用（map 形态才按键合；凭据形态整份覆盖）** ⭐⭐⭐⭐⭐
    static func mergeStationVariable(_ value: String, for sourceUrl: String) {
        guard !sourceUrl.isEmpty else { return }
        let localRaw = variable(for: sourceUrl)
        // ⚠️ 本地/引擎有一边不是 map（凭据形态）⇒ ⇒ 没法按键合 ⇒ 整份处理⭐⭐⭐
        guard let merged = SourceStateMerge.mergeStationVariable(localJSON: localRaw, incomingJSON: value) else {
            // ⭐⭐⭐⭐⭐ **判「空」必须看【原串】，绝不能看「能不能解成 map」**（2026-12-04 真机实证）⭐⭐⭐⭐⭐
            //   ⚠️ 以前用 `SourceStateMerge.decodeStringMap(value).isEmpty` 判空
            //     ⇒ 而 `decodeStringMap` 要求以 `{` 开头 ⇒ **标量 token 也解不出 map**
            //     ⇒ 于是被当成「站方清空了这一格」⇒ **token 每次写进去就被我们清掉** ⭐⭐⭐
            //     ⇒ 真机症状：「获取Token」成功后再点「查询Token」永远报「请输入有效token」（UAA 四合一）
            //   ⇒ 正解：**原串空白**才是「站方清空」；标量（token 串）⇒ **原样整份写**（站方独占这一格）
            let incomingIsBlank = value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if incomingIsBlank {
                // 站方真的清空了这一格 ⇒ 照旧清空
                setVariable("", for: sourceUrl, origin: .station)
                // ⭐⭐⭐ **诊断**（2026-12-04 真机：「同会话能查到、重启后查不到」）
                //   ⇒ 每次引擎写这一格都记一条 ⇒ 一眼看出「谁把它清空了」⭐⭐⭐
                engineLog("[变量] 站方变量写回：清空（引擎传来的值是空的）· \(sourceUrl)")
            } else {
                // 标量（token 串）/ 非 map ⇒ 原样整份写
                setVariable(value, for: sourceUrl, origin: .station)
                engineLog("[变量] 站方变量写回：标量整份写 值长=\(value.count) · \(sourceUrl)")
            }
            return
        }
        setVariable(jsonString(merged), for: sourceUrl, origin: .station)
        engineLog("[变量] 站方变量写回：map 整份写穿 键数=\(merged.count) · \(sourceUrl)")
    }

    /// ⭐⭐⭐⭐⭐ **把表单值【合并】进登录信息槽**（不覆盖站方的其它键）⭐⭐⭐
    ///
    /// ⚠️ **为什么是合并而不是覆盖**：站方的 `loginInfo` 里可能有它自己写的键（token/uid…）⭐⭐⭐
    ///   ⇒ 覆盖 ⇒ 那些键没了 ⇒ 登录态坏掉 ⭐⭐⭐
    // MARK: - ⭐⭐⭐⭐⭐⭐⭐⭐ **写穿时的【按键级保守合并】**（2026-12-01 · 登录态「概率性丢失」根因）⭐⭐⭐⭐⭐⭐⭐⭐
    //
    // ⚠️⚠️⚠️ **用户真机现象**：「有些书源登录是有了，但是是概率性的，第二次点进去又变回原样了」⭐⭐⭐
    //
    // ⭐⭐⭐⭐⭐ **根因（三段）**：
    //   ① 柴阅的 `SourceState.loginInfo` / `.variable` 的 setter **无条件把整份写穿 store** ⭐⭐⭐
    //      （`RuleSession.swift`：`cache.put("userInfo_…")` / `cache.put("sourceVariable_…")`）⭐⭐⭐
    //   ② 而登录页打开时**同时**在跑好几个 op（取行 / 挑最快线路 / 用户点的站方按钮 / 检测）⭐⭐⭐
    //   ③ **先开始的 op 后结束** ⇒ 它写穿的是**它开始时读到的旧快照** ⇒ **盖掉新值** ⭐⭐⭐
    //   ⇒ ⇒ **表现正好是「概率性」**（看谁最后写）⭐⭐⭐⭐⭐
    //
    // ⭐⭐⭐⭐⭐ **解法：写穿时按键级【保守】合并**（纯逻辑 ⇒ 沙盒可编可跑 ⇒ 门禁能真跑）⭐⭐⭐⭐⭐
    //   · **引擎那份整个是空** ⇒ ⇒ **整份清空本地**（⇒ 站方 logout（`putLoginInfo({})`）**仍然生效**）⭐⭐⭐
    //   · **引擎那份非空** ⇒ ⇒ 逐键合并：⭐⭐⭐
    //       - 本地**没有**这个键 ⇒ 采纳引擎的（站方新增）⭐⭐⭐
    //       - 两边同值 ⇒ 不动 ⭐⭐⭐
    //       - 两边都非空但不同 ⇒ **保留本地**（★ 并发的旧快照吃不掉新登录态）⭐⭐⭐
    //   ⇒ ⚠️ **代价（如实记录）**：站方**换** token（不是清空）时不会立刻生效 ⇒
    //     旧 token 一般仍可用 ⇒ 影响可控；彻底解决要靠【引擎侧按键级增量】（下一版）⭐⭐⭐
    //
    static func mergeLoginInfoValues(_ values: [String: String], for sourceUrl: String) {
        guard !sourceUrl.isEmpty, !values.isEmpty else { return }
        var cur = loginInfo(for: sourceUrl)          // 现有（站方写的 + 用户填的）
        for (k, v) in values where !k.isEmpty && !v.isEmpty { cur[k] = v }
        setLoginInfoJSON(jsonString(cur), for: sourceUrl)
    }

    // MARK: 发现页筛选项的「当前值」

    /// ⭐⭐ **用户选过的筛选项值**（2026-10-22）
    ///
    /// 站方（🍒NovelHub 聚合源）的筛选 action **自己写源级变量**（键名是站方定的 `src`/`kind`/…），
    /// 宿主抠不出 paramKey ⇒ 读不到「当前值」⇒ 胶囊上永远显示站方给的 `default`
    /// （而站方的 default 恒为 `chars[0]` ⇒ 切了番茄还显示书旗 ⇒ **用户以为没生效**）❗
    ///
    /// ⇒ 宿主自己记一份「用户选过什么」⇒ 胶囊显示它 ✅
    /// （站方那边的真实状态由站方自己维护，宿主这份只是**显示**用的）
    private static let filterChoicePrefix = "sourcefilter."

    /// 读某个源、某个筛选项的当前值（没选过 = 空串）
    static func filterChoice(for sourceUrl: String, title: String) -> String {
        guard !sourceUrl.isEmpty, !title.isEmpty else { return "" }
        return UserDefaults.standard.string(
            forKey: filterChoicePrefix + sourceUrl + "|" + title) ?? ""
    }

    /// 记下用户选了哪个
    static func setFilterChoice(_ value: String, for sourceUrl: String, title: String) {
        guard !sourceUrl.isEmpty, !title.isEmpty else { return }
        let key = filterChoicePrefix + sourceUrl + "|" + title
        UserDefaults.standard.set(value, forKey: key)
        noteKeyWritten(key)
    }

    /// ⭐⭐⭐⭐⭐ **这个源当前所有【筛选选择】的稳定签名**（2026-12-09）⭐⭐⭐⭐⭐
    ///
    /// ⚠️ **为什么只要「筛选选择」、不要整个站方变量串**：
    ///   站方 jsLib 每次运行都会往站方变量槽写临时变量（`nhAswHost` / `nhQmAgent` / `nhBxPage` …）
    ///   ⇒ 整个变量串**每次都在变** ⇒ 拿它当缓存键 ⇒ **缓存永远不命中** ⭐⭐⭐
    ///   ⇒ 只取【宿主自己记的筛选选择】⇒ 稳定，且正好覆盖「哪些筛选会改变分类列表」⭐⭐⭐
    static func filterChoiceSignature(for sourceUrl: String) -> String {
        guard !sourceUrl.isEmpty else { return "" }
        let prefix = filterChoicePrefix + sourceUrl + "|"
        // ⭐⭐⭐ build942：用**缓存键清单 + 逐键读值**（以前 dictionaryRepresentation 全量复制
        //   ⇒ 这个函数在**主线程**每次 kindsCacheKey 都跑 ⇒ 大 defaults 时直接卡 UI）⭐
        let items = allDefaultsKeys()
            .filter { $0.hasPrefix(prefix) }
            .compactMap { key -> String? in
                guard let v = UserDefaults.standard.string(forKey: key) else { return nil }
                return "\(key.dropFirst(prefix.count))=\(v)"
            }
            .sorted()
        return items.joined(separator: ";")
    }

    // MARK: 登录信息

    /// 读某个源的登录信息（map）
    /// ⭐⭐⭐ **必须经 `loginInfoJSON`（解密后）解析**（2026-12-17 build905）⭐⭐⭐
    ///   ⚠️ 以前直接 JSON 解**原始串** ⇒ 真机物理层是密文 ⇒ 恒 `[:]` ⇒
    ///     登录面板「槽位：登录信息 0 项」、番茄 token 回显空、合并写把已有键当不存在 ⭐⭐⭐
    static func loginInfo(for sourceUrl: String) -> [String: String] {
        let raw = loginInfoJSON(for: sourceUrl)
        guard !raw.isEmpty, let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: String]
        else { return [:] }
        return obj
    }

    /// 写回某个源的登录信息（引擎回传的是 JSON 串）
    static func setLoginInfoJSON(_ json: String, for sourceUrl: String) {
        guard !sourceUrl.isEmpty, !json.isEmpty else { return }
        // ⭐⭐⭐ **物理层存密文**（与柴阅一致）⇒ 门面负责加密；**引擎侧由柴阅自己解** ⭐⭐⭐
        writeLoginRaw(loginInfoEncrypt(json), sourceUrl)
    }

    // MARK: - loginHeader（栖阅机制）

    /// 登录头（栖阅 §9.2：**纯字符串，会自动注入到每次请求头**）
    ///
    /// 用途：番茄 sessionid 这类「不来自 cookie 罐、但每个请求都要带」的凭据。
    /// 聚合源（🍅大灰狼）要 sessionid 才能同步番茄数据，
    /// 而它只能从 cookie 罐里翻 → 在 Safari 登录的读不到 → 一直提示「未登录番茄」。
    /// 有了这个：填一次 → 之后每个请求自动带上 ✅
    /// ⭐⭐⭐⭐⭐ **登录头的物理键 = 柴阅的键空间**（2026-12-03）⭐⭐⭐⭐⭐
    ///   键 = `cache_loginHeader_<源URL>` ⇒ 与柴阅 `cache_loginHeader_` 同一套 ⭐⭐⭐
    private static let headerPrefix = "cache_loginHeader_"
    /// ⭐⭐⭐ **老键前缀**（迁移用）⭐⭐⭐
    private static let legacyHeaderPrefix = "sourceheader."

    static func loginHeader(for sourceUrl: String) -> String {
        migrateLegacyVarsIfNeeded(for: sourceUrl)
        guard !sourceUrl.isEmpty else { return "" }
        return UserDefaults.standard.string(forKey: headerPrefix + sourceUrl) ?? ""
    }

    /// ⭐⭐⭐ **登录头「值变了」的时刻**（2026-12-11）⇒ 403 时能直接说「这个 token 存了 N 天」⭐⭐⭐
    private static let headerAtPrefix = "cache_loginHeaderAt_"

    static func setLoginHeader(_ value: String, for sourceUrl: String) {
        guard !sourceUrl.isEmpty else { return }
        if value.isEmpty {
            UserDefaults.standard.removeObject(forKey: headerPrefix + sourceUrl)
            UserDefaults.standard.removeObject(forKey: headerAtPrefix + sourceUrl)
            noteKeyWritten(headerPrefix + sourceUrl, removed: true)
            noteKeyWritten(headerAtPrefix + sourceUrl, removed: true)
        } else {
            // ⚠️⚠️ **只有值【真的变了】才刷新时刻** ⭐⭐⭐
            //   否则每次 op 把同一个值回写一遍 ⇒ 时刻被刷成「刚刚」⇒ 年龄永远是 0 ⇒ 这条提示就成了摆设⭐⭐⭐
            let cur = UserDefaults.standard.string(forKey: headerPrefix + sourceUrl)
            UserDefaults.standard.set(value, forKey: headerPrefix + sourceUrl)
            noteKeyWritten(headerPrefix + sourceUrl)
            if cur != value {
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: headerAtPrefix + sourceUrl)
                noteKeyWritten(headerAtPrefix + sourceUrl)
            }
        }
    }

    /// ⭐⭐⭐ **登录头（token）是多久以前写进去的**（秒；nil = 不知道 / 老版本没记）⭐⭐⭐
    ///
    /// ⚠️ 真机症状：面板显示「Token:已就绪」却 403 ⇒ 用户只会反复重试 ⇒ 不知道是**过期**了
    ///   ⇒ 聚合源令牌常见 **3 天**有效期 ⇒ 知道年龄就能一句话点破 ⭐⭐⭐
    static func loginHeaderAge(for sourceUrl: String) -> TimeInterval? {
        guard !sourceUrl.isEmpty else { return nil }
        guard let ts = UserDefaults.standard.object(forKey: headerAtPrefix + sourceUrl) as? Double, ts > 0 else {
            return nil
        }
        let age = Date().timeIntervalSince1970 - ts
        return age > 0 ? age : nil
    }

    // MARK: - ⭐⭐⭐⭐⭐ **宿主旧格式登录头的清理**（2026-11-24 真机「Token 格式错误」真凶）⭐⭐⭐⭐⭐

    /// ⭐⭐⭐⭐⭐ **宿主自己的「Cookie: xxx」形态**（栖阅 loginHeader 是纯字符串 ⇒ 老引擎会解析成请求头）⭐⭐⭐
    ///
    /// ⚠️⚠️⚠️ **它会摧毁站方的 token** ⭐⭐⭐（真机「Token 格式错误」的根因）⭐⭐⭐：
    ///   · 站方（书山聚合）把 **token 本身** 存进 loginHeader（`source.putLoginHeader(token)`）⭐⭐⭐
    ///   · 宿主 UI 的「番茄 sessionid」兜底**也**写同一个槽（写成 `"Cookie: sessionid=xxx"`）⭐⭐⭐
    ///   ⇒ ⇒ **两个用途抢一个槽** ⇒ ⇒ 番茄那次写就把站方的 token 冲掉了 💥⭐⭐⭐
    ///   ⇒ ⇒ 站方下一次请求把 `"Cookie: sessionid=xxx"` 当 token 发出去 ⭐⭐⭐
    ///   ⇒ ⇒ 站方解不出 base64 ⇒ ⇒ 回「**Token 格式错误**」⭐⭐⭐⭐⭐
    ///   （站方判定表实测：空 ⇒「请先登录」/ 非 base64 ⇒「Token 格式错误」/ 长度不对 ⇒「Token 长度不正确」）⭐⭐⭐
    ///
    /// ✅ **正解**：这个形态**只可能是宿主自己写的**（站方 token 是裸 base64 ⇒ 绝不会以 "Cookie: " 开头）
    ///   ⇒ 见到就**清掉** ⇒ 用户的设备**不需要重装源/重登**也能自愈 ⭐⭐⭐
    @discardableResult
    static func clearLegacyCookieLoginHeader(for sourceUrl: String) -> Bool {
        let cur = loginHeader(for: sourceUrl)
        guard cur.hasPrefix("Cookie: ") else { return false }
        setLoginHeader("", for: sourceUrl)
        return true
    }

    /// ⭐⭐⭐ **是不是宿主的旧格式**（「Cookie: xxx」）⭐⭐⭐
    static func isLegacyCookieLoginHeader(_ value: String) -> Bool {
        value.hasPrefix("Cookie: ")
    }

    /// 改登录信息里的**一项**（不覆盖别的字段）
    ///
    /// ⚠️ 为什么要这个：站方（🍅大灰狼）的 exploreUrl 会读
    ///    `source.getLoginInfoMap()['手动填写番茄token(可不填)']` →
    ///    没有这个入口时，**在 Safari 里登录的番茄**（cookie 在 Safari 的罐里，
    ///    App 读不到）就永远同步不了数据 → 发现页一直提示「您还未登陆番茄账号」。
    ///    给了手动输入框，用户从番茄网页复制 sessionid 粘进来就能用 ✅
    @discardableResult
    static func setLoginInfoValue(_ key: String, _ value: String, for sourceUrl: String) -> [String: String] {
        guard !sourceUrl.isEmpty, !key.isEmpty else { return [:] }
        var map = loginInfo(for: sourceUrl)
        if value.isEmpty {
            map.removeValue(forKey: key)
        } else {
            map[key] = value
        }
        if let data = try? JSONSerialization.data(withJSONObject: map),
           let json = String(data: data, encoding: .utf8) {
            // ⭐⭐⭐ **必须走 `setLoginInfoJSON`（加密落盘）**（2026-12-17 build905）⭐⭐⭐
            //   ⚠️ 以前直写明文 ⇒ 物理槽形态分裂 ⇒ 引擎/门面各解各的 ⇒ Token 栏重启就丢 ⭐⭐⭐
            setLoginInfoJSON(json, for: sourceUrl)
        }
        return map
    }
}
