import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **轻阅 Lite · 书源适配规则速查（给 AI 修源用）**（2026-12-25 用户：「你要把轻阅的书源适配规则也要给 ai 啊」）⭐⭐⭐⭐⭐
//
//  来源：docs/轻阅Lite-书源制作手册.md + docs/书源适配手册-规则.md（摘成「修源时 AI 必须知道」的要点）
//  ⚠️ 纯 Foundation 常量（沙盒 swiftc 能编）；改文档时记得同步这里（门禁钉了关键标识）
// =============================================================================

enum AISourceGuide {
    static let text = """
轻阅 Lite 书源规则速查（引擎：柴阅 · Legado 3.0 语义）

一、一条规则怎么求值
1) 前缀决定解析器：
   · 默认 CSS：div.list > li ；@css: / @@ 显式 CSS
   · XPath：//div 或 @xpath: / @XPath:
   · JSONPath：$.data.list / $[0] ，或 @json: / @Json:
   · JS：@js:... 或 <js>...</js>
   · 纯正则：$1…$99 取捕获组
2) {{...}} 模板：{{key}} {{page}} {{page+1}}（花括号里可写 JS 表达式）
3) ## 多段：每段各自求值，第一段是结果；任一段抛错 ⇒ 整条规则为空
4) class@attr 取属性：a.jm-card__cover@href / span.title@text
5) @get:{...} / @put:{...}：读 / 写书源变量
6) 内容是 JSON 时必须用 JSONPath（或 @json:）；用 CSS 选择器永远匹配不到

二、源级字段
bookSourceUrl（唯一标识、导入合并键） · bookSourceName · bookSourceGroup（,;，；分隔多个） · bookSourceType（0文本 1图片 2音频 3视频）
enabled / enabledExplore / enabledCookieJar
header（请求头 JSON 文本，或 @js:；UA 用移动端）
searchUrl（可用 {{key}} {{page}}） · exploreUrl（返回 JSON 数组字符串；静态或 @js:，末行表达式即返回值）
jsLib（公共函数库） · loginUrl（登录脚本 + 函数库） · loginUi（登录面板 JSON 或 @js:） · loginCheckJs
ruleSearch · ruleExplore · ruleBookInfo · ruleToc · ruleContent · ruleReview

三、规则对象里的字段（照抄即可）
ruleSearch / ruleExplore：bookList name author intro kind lastChapter updateTime bookUrl coverUrl wordCount（ruleSearch 另有 checkKeyWord）
ruleBookInfo：init name author intro kind lastChapter updateTime coverUrl tocUrl wordCount canReName downloadUrls
ruleToc：chapterList chapterName chapterUrl preUpdateJs formatJs isVolume isVip isPay updateTime nextTocUrl
ruleContent：content title subContent nextContentUrl webJs sourceRegex replaceRegex imageStyle imageDecode payAction callBackJs
（ruleExplore 不写时引擎会拿 ruleSearch 兜底）

四、硬规矩与踩过的坑
· 变量三槽不能混：书源变量（source.get/put、@get/@put）放令牌 / 设备号等长期凭据；站方变量（source.getVariable()/setVariable()，一整串 JSON）放平台 / 线路状态；登录信息（source.putLoginInfo/getLoginInfoMap）。把令牌写进站方变量 ⇒ 宿主整格覆盖 ⇒ 掉登录 / 筛选被重置
· 书源变量键名自己定（token / did / session），别和站方变量重名
· jsLib 顶层符号加前缀防撞名；jsLib 与 loginUrl 互相引用时前缀必须一致
· @js: 铁律：末行表达式即返回值（不能顶层 return）；薄壳先 typeof x !== 'undefined' 兜底；result 已是原始文本，别再 String(裸对象)
· 改 JS 名字用 AST（acorn），不要用正则
· 正文多页用 ruleContent.nextContentUrl；去广告用 ruleContent.replaceRegex（##正则##替换）
· 目录 0 章常见原因：ruleToc.chapterUrl 为空；详情整片空：模板 / 薄壳问题；发现 0 分类：exploreUrl 抛错（缺 typeof 兜底）或站方门禁
· 轻阅正文不走 useWebView 渲染委托 ⇒ 别把正文压在 webJs / useWebView 上
· 交付给轻阅的书源 JSON 不带 canReName
· 登录 cookie：sessionid 与 sessionid_ss 都认；换设备 401 用 loginHeader（map 形态）

五、JS 全局（名字固定，别猜）
java.ajax(url[,{header}]) 返回响应对象（.body / .code / .headers）；java.get(url,header,timeout) / java.post 返回字符串；java.ajaxAll([...])；java.connect
java.base64Encode / base64Decode、java.md5Encode、java.digestHex、java.HMacHex、java.deviceID、java.encodeURI、java.timeFormat、java.t2s / s2t、java.log(msg)、java.refreshExplore()、java.startBrowser(url,title)、java.startBrowserAwait(url,title)
source.get(k) / put(k,v)、source.getVariable() / setVariable(str)、source.getLoginInfoMap() / putLoginInfo(obj)、source.getLoginHeaderMap() / putLoginHeader(obj)
cookie.getCookie(url) / setCookie(url,str) / removeCookie(url)
cache.get / put / delete(key, value, saveTime)
book.*（name author bookUrl …）、chapter.*（title url index …）
规则求值上下文：result、baseUrl、page、key；发现页筛选 action 里还有 infoMap

六、引擎规则库（compat）—— 修「引擎没模拟的 API」时用，不改书源
· 轻阅在引擎 JSPrelude 之后、书源 jsLib 之前执行本源 pre；书源 jsLib 之后执行本源 post（按 bookSourceUrl 匹配）
· 能补：Packages.*（如 Packages.android.os.Build）、全局裸类名（BigInteger / Cipher / MediaType 等）、java.* 缺失函数（getThemeMode 等）、okhttpPost/okhttpGet（可转 java.ajax）
· 优先用 compat 补，不要把这些垫片塞进书源 jsLib（逐源 hack）；只有本源的规则问题才改书源字段
· 不能补：Swift 引擎行为（解析 / 网络 / UI）——那些只能发版
"""
}