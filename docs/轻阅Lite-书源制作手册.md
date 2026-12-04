# 轻阅 Lite · 书源制作手册

> 面向对象：**要给轻阅 Lite 写书源 / 改书源** 的人。
> 引擎：**柴阅 / Chaiyue**（`LegadoEngine/Sources/Chaiyue*`），语义对齐 **Legado 3.0**。
> 本文所有 API 名字都是从引擎源码里抄的，不是猜的；照着写就能跑。
> 配套文档：`docs/书源适配手册-规则.md`（只讲「适配哪些规则」）、`docs/书源支持层设计.md`（宿主侧契约）。

---

## 0. 三十秒速查

| 你要做的事 | 去哪一节 |
|---|---|
| 从零写一个能跑的书源 | [§2 最小书源](#2-5-分钟跑通最小书源) |
| 写一条「从 HTML 里取某一项」的规则 | [§4 规则语法](#4-规则语法) |
| 知道站方 JS 里能用哪些函数 | [§5 JS API 全表](#5-站方可用的-js-api-全表) |
| 存 / 取登录态、令牌 | [§6 变量三槽](#6-变量三槽铁律别混写) |
| 做登录面板 | [§7 登录](#7-登录) |
| 做发现页（分类 / 筛选栏） | [§8 发现页](#8-发现页exploreurl--ruleexplore) |
| 出包前自检 | [§10 自检清单](#10-出包前自检清单) |
| 页面是空的 / 没反应 | [§11 静默失效速查表](#11-静默失效速查表) |

---

## 1. 引擎是怎么跑一条规则的

书源是一份 JSON。里面每条「规则」都是一个字符串，引擎按下面的顺序解释它：

1. **看前缀**决定用哪种解析器（CSS / XPath / JSONPath / 正则 / JS）。
2. **拆模板**：`{{...}}` 里是 JS，引擎求值后拼进规则串。
3. **拆多段**：`##` 把一条规则切成多段，取**第一段**的结果。
4. **执行**：用选定解析器在（上一级规则取到的）内容里找值。

所以一条规则的典型形态是「**先定位，再取属性**」：

```
@css:div.list > li:nth-child(2)
```

同一个选择器可以连续写多段，每段用 `##` 分隔，**每段各自求值**，第一段是结果：

```
@css:div.list > li:nth-child(2)##a.title@href
```

---

## 2. 5 分钟跑通：最小书源

下面这份是**结构完整**的最小书源：能发现、能搜、能取详情、能取目录、能取正文。

```jsonc
{
  "bookSourceUrl": "com.example.demo",
  "bookSourceName": "示例源",
  "bookSourceGroup": "演示",
  "bookSourceType": 0,
  "enabled": true,
  "enabledExplore": true,
  "enabledCookieJar": true,

  "header": "{\"User-Agent\":\"Mozilla/5.0 (Linux; Android 12) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120 Mobile Safari/537.36\"}",

  "exploreUrl": "[\n  {\"title\":\"首页推荐\",\"url\":\"https://example.com/api/rank?page={{page}}\"}\n]",

  "searchUrl": "https://example.com/api/search?q={{key}}&page={{page}}",

  "ruleExplore": {
    "bookList": "$.data.list[*]",
    "name": "$.name",
    "author": "$.author",
    "bookUrl": "$.bookId",
    "coverUrl": "$.cover",
    "kind": "$.tag",
    "lastChapter": "$.lastChapter",
    "intro": "$.intro"
  },

  "ruleSearch": {
    "bookList": "$.data.list[*]",
    "name": "$.name",
    "author": "$.author",
    "bookUrl": "$.bookId",
    "coverUrl": "$.cover",
    "kind": "$.tag",
    "lastChapter": "$.lastChapter",
    "intro": "$.intro"
  },

  "ruleBookInfo": {
    "name": "$.name",
    "author": "$.author",
    "intro": "$.intro",
    "coverUrl": "$.cover",
    "kind": "$.tag",
    "lastChapter": "$.lastChapter",
    "tocUrl": "$.tocUrl"
  },

  "ruleToc": {
    "chapterList": "$.data.chapters[*]",
    "chapterName": "$.title",
    "chapterUrl": "$.url"
  },

  "ruleContent": {
    "content": "$.data.content"
  }
}
```

**要点**：

- 规则里 `{{key}}` / `{{page}}` / `{{page+1}}` 是引擎注入的变量；`{{...}}` 里可以写 JS 表达式。
- `bookUrl` 填**书源内部能认的 id**（不是完整 URL 更好，因为引擎会自动补 baseUrl）。
- `chapterUrl` **不能为空** ⇒ 空了章节会被整片丢掉（这是最常见的「目录 0 章」）。
- `header` 里的 **User-Agent 要用移动端** ⇒ 很多站给桌面 UA 会返回另一个页面 ⇒ 表现为「0 本」。
- 导入方式：书源管理 → 右上角「导入书源」→ 选这个 JSON 文件。

---

## 3. 字段总表

### 3.1 源级字段

| 字段 | 类型 | 谁求值 | 说明 |
|---|---|---|---|
| `bookSourceUrl` | string | — | **源的唯一标识**，也是导入合并的键 |
| `bookSourceName` | string | — | 显示名 |
| `bookSourceGroup` | string | — | 分组；用 `,` `;` `，` `；` 分隔多个 |
| `bookSourceType` | int | — | 0=文本 1=图片 2=音频 3=视频 |
| `bookSourceComment` | string | — | 站方自己看的说明 |
| `variableComment` | string | — | **站方默认变量表的说明**（宿主会读它来展示「书源变量」） |
| `enabled` | bool | — | 是否启用 |
| `enabledExplore` | bool | — | 是否出现在发现页 |
| `enabledCookieJar` | bool | — | 是否使用 cookie 罐 |
| `eventListener` | bool | — | 是否注册事件监听 |
| `customButton` | bool | — | 是否给这个源加自定义按钮 |
| `customOrder` | int | — | 排序权重（小的在前） |
| `concurrentRate` | string | 引擎 | `"n"` = 两次请求至少隔 n 毫秒；`"n/ms"` = ms 内最多 n 次 |
| `header` | string | 引擎 | 请求头 JSON 文本，或 `@js:` / `<js>` 脚本 |
| `jsLib` | string | 引擎 | **公共函数库**（见 §6 铁律 2） |
| `loginUrl` | string | 引擎 | **登录脚本 + 函数库**（见 §7） |
| `loginUi` | string | 引擎+宿主 | 登录面板定义（静态 JSON 或 `@js:`） |
| `loginCheckJs` | string | 引擎 | 登录态探测脚本 |
| `coverDecodeJs` | string | 引擎 | 封面解密 |
| `exploreUrl` | string | 引擎 | 发现页（见 §8） |
| `exploreScreen` | string | — | 发现页自定义界面（少数源用） |
| `searchUrl` | string | 引擎 | 搜索地址（`{{key}}` / `{{page}}`） |
| `ruleExplore` | object | 引擎 | 发现页规则（见 §3.2） |
| `ruleSearch` | object | 引擎 | 搜索规则 |
| `ruleBookInfo` | object | 引擎 | 详情规则 |
| `ruleToc` | object | 引擎 | 目录规则 |
| `ruleContent` | object | 引擎 | 正文规则 |
| `ruleReview` | object | 引擎 | 段评规则 |
| `respondTime` | int | 引擎 | 响应耗时统计（毫秒） |
| `weight` | int | — | 权重 |
| `lastUpdateTime` | int64 | — | 更新时间戳 |

### 3.2 规则对象里的字段名（照抄即可）

| 规则对象 | 可用字段 |
|---|---|
| `ruleExplore` | `bookList` `name` `author` `intro` `kind` `lastChapter` `updateTime` `bookUrl` `coverUrl` `wordCount` |
| `ruleSearch` | 同上 + `checkKeyWord` |
| `ruleBookInfo` | `init` `name` `author` `intro` `kind` `lastChapter` `updateTime` `coverUrl` `tocUrl` `wordCount` `canReName` `downloadUrls` |
| `ruleToc` | `chapterList` `chapterName` `chapterUrl` `preUpdateJs` `formatJs` `isVolume` `isVip` `isPay` `updateTime` `nextTocUrl` |
| `ruleContent` | `content` `title` `subContent` `nextContentUrl` `webJs` `sourceRegex` `replaceRegex` `imageStyle` `imageDecode` `payAction` `callBackJs` |

⭐ **`ruleExplore` 不写也能跑**（引擎会拿 `ruleSearch` 兜底），但**建议补上** —— 搜索页和发现页的结构常常不一样。

⭐ **`ruleBookInfo` 的各字段是各自独立求值的** ⇒ 别让它们共用一个上下文对象 ⇒ 每个字段写自己的薄壳。

---

## 4. 规则语法

### 4.1 前缀：决定用哪个解析器

| 写法 | 解析器 | 说明 |
|---|---|---|
| `div.list > li` | **CSS**（默认） | 最常用 |
| `@CSS:div.list` | CSS | 显式写 CSS（默认就是 CSS，标出来更保险） |
| `@@div.list` | CSS | 等价于 `@CSS:` |
| `//div` | **XPath** | 以 `/` 开头 ⇒ 自动按 XPath |
| `@XPath://div` | XPath | 显式 |
| `$.data.list` | **JSONPath** | 以 `$.` / `$[` 开头 ⇒ 自动按 JSONPath |
| `@Json:$.data.list` | JSONPath | 显式 |
| `@js:...` / `<js>...</js>` | **JS** | 自己取（见 §4.4） |
| 纯正则 | **正则** | 引擎会按 `$1`…`$99` 取捕获组 |

⭐ **JSONPath 与 CSS 混写会翻车**：内容是 JSON 时用 CSS 选择器 ⇒ 永远匹配不到。

### 4.2 `class@attr`（Legado 扩展，柴阅支持）

选择器后面跟 `@属性名`，表示「用这个选择器定位元素，然后取它的某个属性」：

```
a.jm-card__cover@href        → 取 <a class="jm-card__cover"> 的 href
span.title@text              → 取它的文本
```

### 4.3 `{{...}}` 模板与 `@get:` / `@put:`

| 写法 | 作用 |
|---|---|
| `{{key}}` `{{page}}` `{{page+1}}` | 注入引擎变量；`{{...}}` 里可以写 JS 表达式 |
| `{{someVar}}` | 取**站方变量**（§6） |
| `@get:{...}` | 取**书源变量**（§6） |
| `@put:{...}` | 写**书源变量**（同一次求值里生效） |
| `$1` … `$99` | 正则捕获组 |

⭐ **变量名 ≠ 键名**：书源变量和站方变量是**两套**，键名得自己定，别混用（§6）。

### 4.4 `@js:` 怎么写

```js
@js:
var __out = [];
// ... 你的逻辑，push 到 __out
JSON.stringify(__out);
```

⭐⭐⭐ **铁律**

1. **末行表达式即返回值** ⇒ 最后一行写 `JSON.stringify(__out);`（**有分号也行**）。
2. **不能有顶层 `return`** ⇒ 用「最后一行是表达式」来返回。
3. **薄壳要兜底**：`result` / `book` / `baseUrl` / `page` / `key` 这些全局**可能不存在**，一律 `typeof x !== 'undefined'` 先判。
4. **`result` 绑成裸对象时**，`String(result)` 会变成 `[object Object]` ⇒ 站方若写 `JSON.parse(String(result))` 就整片为空 ⇒ **宿主侧已保证 `result` 是原始 JSON 文本**，但你自己在 JS 里 `JSON.parse` 之后**别再 `String()` 回去**。

### 4.5 多段（`##`）

```
@css:div.list > li:nth-child(2)##a.title@href
```

- 第一段：定位（结果 = 那个元素）
- 第二段：在第一段的结果里继续找（结果 = 属性值）

⭐ 多段的**每一段都单独求值**，任一段抛错 ⇒ 整条规则为空 ⇒ 字段整片消失。

---

## 5. 站方可用的 JS API 全表

引擎把下面这些对象挂在全局（名字就是这些，**不要猜**）：

| 全局 | 什么时候有 | 是什么 |
|---|---|---|
| `java` | 永远 | 原生能力（网络 / 浏览器 / 编码 / 加密 / 设备信息） |
| `source` | 永远 | 当前书源（变量、登录信息、登录头） |
| `cookie` | 永远 | cookie 罐 |
| `cache` | 永远 | 缓存（内存 / 文件） |
| `book` | 详情 / 目录 / 正文规则里 | 当前书 |
| `chapter` | 正文规则里 | 当前章节 |
| `result` | 规则求值时 | 上一级规则取到的**原始文本** |
| `baseUrl` | 规则求值时 | 当前 baseUrl |
| `page` / `key` | 列表规则里 | 页码 / 搜索词 |
| `infoMap` | 发现页筛选 action 里 | 当前筛选值（见 §8） |

### 5.1 `java.*`

**网络**

| 方法 | 说明 |
|---|---|
| `java.ajax(url)` | GET，返回响应对象（见 §5.6） |
| `java.ajax(url, {header})` | 带请求头的 GET（返回对象） |
| `java.ajaxAll([url…])` | 并发多个，返回数组 |
| `java.get(url, header, timeout)` | 原始 GET（**返回字符串**） |
| `java.post(url, body, header, timeout)` | 原始 POST |
| `java.head(url, header, timeout)` | HEAD |
| `java.connect(url, header)` | 只要响应头（走代理/重定向） |

⭐ **`java.get` / `java.post` 返回字符串，`java.ajax` 返回响应对象** ⇒ 用 `java.ajax` 时记得取 `.body`。

⭐⭐⭐ **URL 后缀 `,{json}`**：站方常用 `url,{"method":"POST","body":"…"}` 这种写法来指定方法与请求体 ⇒ 引擎会解析它。

**Cookie / 缓存 / 文件**

| 方法 | 说明 |
|---|---|
| `java.getCookie(url)` / `java.getCookie(url, key)` | 读 cookie |
| `java.cacheFile(url, saveTime)` | 下载并缓存一个文件（返回路径） |
| `java.importScript(url)` | 下载并执行一个外部 JS（**只支持网络地址**） |

**浏览器与界面**

| 方法 | 说明 |
|---|---|
| `java.startBrowser(url, title)` | 打开**内置浏览器**（推荐：cookie 能读回来） |
| `java.startBrowserAwait(url, title)` | 同上，但**等用户关掉**才返回（配合 `java.log` 收结果） |
| `java.startBrowserDp(url, title)` | 带下载点的浏览器 |
| `java.showBrowser(url, title, html, js)` | 渲染一段 HTML/JS |
| `java.showReadingBrowser(url, title, html, js)` | 阅读器内的浏览器 |
| `java.webView(html, url, js)` | 渲染一个 HTML（用于 `useWebView` 正文） |
| `java.webViewGetSource(url)` | 取网页源码 |
| `java.getVerificationCode()` | 弹验证码输入框 |
| `java.toast(msg)` / `java.longToast(msg)` | 轻提示 |
| `java.log(msg)` / `java.logType(type, msg)` | 写引擎日志（用户能在「引擎日志」面板看到） |
| `java.refreshExplore()` | 刷新发现页（**筛选 action 的第 ⑤ 步**） |
| `java.searchBook(keyword)` | 跳去搜索 |
| `java.open(name, url, title)` | 打开一个页面 |

**解析器**

| 方法 | 说明 |
|---|---|
| `java.getElement(html)` | 取单个 DOM 元素（见 §5.7） |
| `java.getElements(html)` | 取多个 DOM 元素 |
| `java.setContent(html, baseUrl)` | 把 HTML 塞进后台 WebView |
| `java.getString(content, isUrl)` | 按 CSS 取一段文本 |
| `java.getStringList(content, isUrl)` | 按 CSS 取一批文本 |
| `java.put(key, value)` | 写宿主侧键值（宿主没实现时退化为写书源变量） |
| `java.getSource()` | 拿 `source` 对象 |
| `java.getTag()` | 书源名 |

**编码 / 加密 / 设备**

| 方法 | 说明 |
|---|---|
| `java.base64Encode(bytes, flags)` / `java.base64Decode(str, flags)` / `java.base64DecodeToByteArray(str)` | Base64 |
| `java.hexEncodeToString(bytes)` / `java.hexDecodeToString(str)` / `java.hexDecodeToByteArray(str)` | 十六进制 |
| `java.strToBytes(str, charset)` / `java.bytesToStr(bytes, charset)` | 编码转换（`utf8ToGbk` 同理） |
| `java.md5Encode(str)` / `java.md5Encode16(str)` | MD5 |
| `java.digestHex(alg, bytes)` / `java.digestBase64Str(alg, bytes)` | 摘要（SHA 系列） |
| `java.HMacHex(alg, key, bytes)` / `java.HMacBase64(alg, key, bytes)` | HMAC |
| `java.createSymmetricCrypto(...)` | 对称加密 |
| `java.encrypt(...)` / `java.decrypt(...)` / `java.encryptHex(...)` / `java.decryptStr(...)` | 简写 |
| `java.randomUUID()` | UUID |
| `java.deviceID()` / `java.androidId()` | 设备号（站方拿来做签名） |
| `java.getWebViewUA()` | 内置 WebView 的 UA |
| `java.timeFormat(ms, fmt)` / `java.timeFormatUTC(ms, fmt)` | 时间格式化 |
| `java.htmlFormat(html)` | 保留图片的 HTML 清洗 |
| `java.t2s(str)` / `java.s2t(str)` | 繁简转换 |
| `java.toNumChapter(str)` | 中文章节号 → 数字 |
| `java.encodeURI(str)` | URI 编码 |
| `java.sleep(ms)` | 阻塞等待（最多 30 秒） |
| `java.cipher(...)` / `java.digest(...)` / `java.hmac(...)` / `java.base64Encode/Decode` / `java.urlEncode` | 底层原生版（字节数组） |

### 5.2 `source.*`（当前书源）

| 方法 | 说明 |
|---|---|
| `source.get(key)` / `source.put(key, value)` | 读/写**书源变量**（§6） |
| `source.getVariable()` / `source.setVariable(str)` | 读/写**站方变量**（整串 JSON） |
| `source.getLoginInfo()` / `source.getLoginInfoMap()` | 读**登录信息**（整串 / map） |
| `source.putLoginInfo(obj)` / `source.removeLoginInfo()` | 写 / 清登录信息 |
| `source.getLoginHeader()` / `source.getLoginHeaderMap()` / `source.putLoginHeader(obj)` / `source.removeLoginHeader()` | 登录头（**会自动注入到每次请求**） |
| `source.getLoginJs()` | 拿 `loginUrl` 里的登录脚本 |
| `source.login()` | 执行站方的登录流程（**配合 `loginUrl`**） |
| `source.getHeaderMap(hasLoginHeader)` | 拿最终请求头 map |
| `source.refreshExplore()` | 刷新发现页 |
| `source.refreshJSLib()` | 刷新 `jsLib` |
| `source.putConcurrent(rate)` | 设置并发限制 |
| `source.getKey()` / `source.getTag()` | 源 id / 源名 |

属性：`bookSourceUrl` `bookSourceName` `bookSourceGroup` `bookSourceType` `bookSourceComment` `variableComment` `header` `jsLib` `loginUi` `loginUrl` `searchUrl` `exploreUrl` `concurrentRate` `enabledCookieJar` `variable` |

### 5.3 `cookie.*`

| 方法 | 说明 |
|---|---|
| `cookie.getCookie(url)` | 读该域的 cookie 串 |
| `cookie.getKey(url, key)` | 读某个键 |
| `cookie.setCookie(url, str)` | 写 |
| `cookie.replaceCookie(url, str)` | 整条替换 |
| `cookie.removeCookie(url)` | 清 |
| `cookie.getCookieNoSession(url)` | 取不含会话 cookie 的部分 |

### 5.4 `cache.*`

`cache.put(key, value, saveTime)` `cache.get(key)` `cache.delete(key)`
`cache.putFile(key, value, saveTime)` `cache.getFile(key)`（落文件）
`cache.putMemory(key, value)` `cache.getFromMemory(key)` `cache.deleteMemory(key)`（只放内存）

### 5.5 `book.*` / `chapter.*`

`book`：`bookUrl` `name` `author` `intro` `kind` `coverUrl` `customCoverUrl` `customIntro` `tocUrl` `tocHtml` `infoHtml` `origin` `originName` `totalChapterNum` `durChapterIndex` `durChapterTitle` `durChapterPos` `wordCount` `type` `order` `variable` `charset` `readConfig` |
`book` 方法：`book.getVariable(k)` `book.putVariable(k, v)` `book.putCustomVariable(v)` `book.getCustomVariable()` `book.getUseReplaceRule()` `book.setUseReplaceRule(b)` `book.getReverseToc()` |

`chapter`：`title` `url` `baseUrl` `bookUrl` `index` `isVolume` `isVip` `isPay` `tag` `resourceUrl` `wordCount` `variable` |
`chapter` 方法：`chapter.getVariable()` `chapter.putVariable(v)` `chapter.getAbsoluteURL()` |

### 5.6 响应对象（`java.ajax` 的返回值）

`body`（正文文本）`raw`（原始字节）`code` / `statusCode` `headers` `header`（单个头）`cookies` `url` `message` |

### 5.7 DOM 元素对象（`java.getElement` / `java.getElements`）

`tagName` `id` `text` `ownText` `html` `outerHtml` `data` `children` `parent` `attr(name)` `hasAttr(name)` `absUrl()` `select(sel)` `selectFirst(sel)` `getElementById` `getElementsByClass` `getElementsByTag` `remove()` |

---

## 6. 变量三槽（铁律：别混写）

轻阅 / 柴阅里有**三套**互不相干的存储。写错槽位 = 静默互相覆盖。

| 槽 | 存取方式 | 放什么 | 生命周期 |
|---|---|---|---|
| **书源变量** | `source.get(k)` / `source.put(k, v)`；规则里 `@get:{...}` / `@put:{...}` | 令牌、设备号、账号等**长期凭据** | 跟源走，导出会带上 |
| **站方变量** | `source.getVariable()` / `source.setVariable(json)` | 站方自己的状态（当前线路、当前平台…） | 跟源走，导出会带上 |
| **登录信息** | `source.putLoginInfo(obj)` / `source.getLoginInfoMap()` | 登录表单 / 登录后拿到的信息 | 跟源走 |

⭐⭐⭐ **铁律**

1. **令牌放「书源变量」，不放「站方变量」**。站方变量是「站方自己写的状态」，宿主可能为了「下拉框自愈」
   去**改站方变量整格** ⇒ 令牌被一起冲掉 ⇒ **用户莫名掉登录**。
2. **别让宿主覆盖站方变量整格**：站方常在 `exploreUrl` 开头做「下拉框显示值 ↔ 源变量实际值」的双向同步，
   宿主一整格覆盖就把它的标记冲掉了。
3. **书源变量的键名自己定**（如 `token` / `did` / `session`），**不要和站方变量重名**。
4. `source.getVariable()` 返回的是**一整串 JSON 文本** ⇒ 自己 `JSON.parse`；写回也写**整串 JSON**。
5. **标量 token 别被当成 map 清掉**：站方变量里若某一项是纯字符串，别在整格覆盖时把它删了。

---

## 7. 登录

### 7.1 三种登录形态（缺一不可）

| # | 形态 | 站方怎么写 | 宿主怎么调 |
|---|---|---|---|
| ① | **表单登录** | `loginUi` 给出行，`loginUrl` 给 `login()` | 点行按钮 → 跑 `loginJs + action` |
| ② | **网页登录**（没有表单） | `loginUrl` 是纯 URL 或 `@js:` 薄壳，**没有 `loginUi`** | 主「登录」按钮 → 弹**内置浏览器**；关掉后把 cookie 同步回引擎 |
| ③ | **JS 登录** | `loginUrl` 是 `@js:` / `<js>`，内部调 `java.startBrowser(...)` | 跑站方脚本（浏览器由它自己弹） |

⭐⭐⭐ **形态 ② 是最容易漏的**：很多源**根本没有登录表单**，就是「点进去直接进网站」⇒
必须让宿主**主「登录」按钮走 `loginUrl`**，否则站方的登录脚本压根没跑 ⇒ **点了完全没反应**。

### 7.2 `loginUi` 条目怎么写

```jsonc
{
  "name": "jmModeN",                       // 技术名
  "viewName": "jmModeLabel('漫画')",       // ★ 人话名（**表达式**）
  "type": "button",                        // text / password / button / toggle / select
  "action": "jmSetMode(java,'漫画')",      // ★ 按钮动作
  "chars": ["男频", "女频"],              // select 用
  "default": "男频",                        // select 用
}
```

⭐ `viewName` 是**表达式**，需要引擎求值；**字面量**（`'🌐 发布页地址'`）直接剥引号用。

### 7.3 ⭐⭐⭐ cookie 的四个坑（真机踩过）

1. **两个 cookie 罐**：浏览器（WKWebView）的罐 ≠ 引擎（URLSession）的罐。
   内置浏览器关闭时会把 **当前域名**的 cookie 复制进引擎那个罐 ⇒ **必须用内置浏览器**（`java.startBrowser`），
   跳系统 Safari 的话 cookie 在 Safari 罐里，**永远读不回来**。
2. **下滑关掉内置浏览器 ⇒ cookie 不同步**：同步只发生在点「关闭」按钮时。
   ⇒ 站方若引导用户「随便关掉」，登录就白登了。**登录完请点「关闭」**。
3. **只同步当前 URL 域名下的 cookie**：登录若停在第三方域名（OAuth / 扫码）就关掉，目标站的 cookie 会被跳过。
4. **`sessionid` vs `sessionid_ss`**：番茄新版登录发的键是 `sessionid_ss`，
   而不少聚合源的老正则只认 `sessionid=` ⇒ 抠不到 ⇒ 「明明登了却说未登录」。
   ⇒ **登录成功的判断请同时认两种键名**（`/sessionid(?:_ss)?=/`）。

### 7.4 登录信息写哪

- 站方在 `login()` 里 `source.putLoginInfo({...})` ⇒ 宿主显示成「已登录」并能读回来。
- 需要**自动注入到每次请求**的头（Cookie / Authorization）⇒ 用 **`loginHeader`**：
  `source.putLoginHeader({"Cookie":"xxx"})` ⇒ 引擎会把它注入到该源的所有请求。
- ⚠️ **别把 `loginHeader` 写成 `"Cookie: xxx"` 这种字符串**（带冒号）⇒ 那是字符串形态，**注入不了请求头**，纯破坏。
  要写就写 map 形态：`{"Cookie":"xxx"}`。

---

## 8. 发现页（exploreUrl / ruleExplore）

### 8.1 `exploreUrl` 返回什么

一段 **JSON 数组字符串**，元素两类：

```jsonc
// 分类（可点 ⇒ 请求这个 url）
{ "title": "👨完结榜", "url": "https://host/api/rank?type=4&page={{page}}", "style": {…} }

// 筛选栏（点不 ⇒ 改变量）
{ "title": "平台", "type": "select", "chars": ["书旗","番茄"], "default": "书旗",
  "action": "(function(){ … })()", "style": {…} }
```

⭐ **铁律**：**不能有顶层 `return`**；**末行表达式即返回值**；只返回 JSON 数组字符串。

### 8.2 宿主怎么分「分类」与「筛选栏」（**只看 `type`**）

| 站方返回 | 判定 | 去处 |
|---|---|---|
| `type` 缺省或 `"url"` 且 `url` **非空** | 分类 | 点了会请求它 |
| `type` 缺省或 `"url"` 且 `url` **为空** | 组标题（装饰行） | 只给后面的项分组 |
| `type != "url"`（`select`/`toggle`/`button`） | **筛选栏** | 显示成筛选控件 |

⭐⭐⭐ **判定顺序是「先看 type，再判组标题」** ⇒ 否则「`url` 为空 + `type:"select"`」的筛选项会被当组标题扔掉
⇒ **那个源就没有筛选栏**。

⭐⭐⭐ **有的源整个发现页全是 `type:"select"`（没有 URL 分类）** ⇒ 它靠「切换筛选状态」出内容
⇒ 宿主必须认 `type != "url"` 的项。

### 8.3 筛选 action 的五步契约（缺一不可）

```js
(function(){
  var c = {}; try { c = JSON.parse(source.getVariable() || '{}'); } catch (e) {}
  var v = infoMap['平台'];                                   // ① 取用户选的值
  var m = {"番茄":"番茄","七猫":"七猫"};                    // ② 值映射（可省）
  var nv = (v!==null && v!==undefined && m[v]!==undefined) ? m[v] : '默认';
  c['src'] = nv;                                             // ③ 写进站方变量
  try { source.setVariable(JSON.stringify(c)); } catch (e) {}
  try { infoMap.put('平台', nv); } catch (e) {}               // ④ 回写下拉框（不回写 = 下拉不重绘）
  try { java.refreshExplore(); } catch (e) {}                 // ⑤ 刷新发现页
})()
```

⭐ **键名 ≠ 筛选标题**（「平台」写的是 `src`、「📚类型」写的是 `kind`）⇒ **宿主不能猜键名**
⇒ ⇒ **正确做法就是让站方 action 自己写**（它知道该写哪个键）。

### 8.4 「发现页空」怎么分责

| 现象 | 谁的责任 |
|---|---|
| 站方返回的标题是「XX 暂无发现页数据」/「加载失败，请检查服务器/登录」 | **站方状态**（没选源 / 该源当下没数据 / 登录失效） |
| `exploreUrl` **抛异常**（分类项为 0） | **你的脚本炸了** |
| 有分类但**没有筛选栏** | 站方输出的是 `type != "url"` 的项 ⇒ 检查站方有没有写 `type` |
| 书单 0 本（分类有） | `ruleExplore` 不匹配 / **线路变量指向已挂的线路** |

⭐ **线路变量**：很多聚合源有多线路，站方把「当前线路」写在站方变量里。
用户点过「一键获取线路」后，站方测速可能写进一条**已挂**的线路 ⇒ 发现页请求它 ⇒ 0 本。
⇒ **写线路时要做失败自愈**：0 本 ⇒ 备份 ⇒ 清掉（回落默认主站）⇒ 重试一次。

---

## 9. 搜索 / 详情 / 目录 / 正文

| 规则 | 要点 |
|---|---|
| `ruleSearch.bookList` | CSS 选择器（**逗号 = 并集**：`li.jm-card,li.jm-vcard`） |
| `ruleSearch.bookUrl` | 支持 `class@attr` 扩展，例：`a.jm-card__cover@href` |
| `ruleSearch.coverUrl` | 常见写法 `@js:`（很多站真实图在 `data-src`） |
| `ruleBookInfo` | 各字段**独立求值** ⇒ 各自薄壳，别共用上下文 |
| `ruleToc.chapterUrl` | ⚠️ **为空 ⇒ 章节被丢** |
| `ruleToc.preUpdateJs` | 拿目录前的准备脚本（比如先请求一个带 token 的接口） |
| `ruleContent.content` | 需要 JS 渲染时 ⇒ 分析规则返回值里带 `useWebView` ⇒ 宿主用后台 WebView 渲染 |
| `ruleContent.imageStyle` | 图片加载方式（如 `../` 补全、`full` 大图） |
| `ruleContent.nextContentUrl` | 下一章地址（做「下一章」按钮） |

⭐ **`result` 绑 JSON 对象时**：`String(result)` 必须回到**原始 JSON 文本**
⇒ 站方常写 `JSON.parse(String(result))` ⇒ 若宿主把 `result` 绑成裸对象 ⇒ `String(result)` = `[object Object]`
⇒ **整片字段为空**。宿主侧已保证 `result` 是原始文本，但你自己在 JS 里 `JSON.parse` 之后**别再 `String()` 回去**。

---

## 10. 出包前自检清单

**发现页**

- [ ] `exploreUrl` 求值 ⇒ **分类数 > 0**
- [ ] `exploreUrl` 求值 ⇒ **筛选项数 > 0**（0 ⇒ 检查站方有没有输出 `type != "url"` 的项）
- [ ] 每个筛选 action 单测：改值 ⇒ 站方变量对应键变了 ⇒ `infoMap` 回写了 ⇒ `java.refreshExplore()` 调了
- [ ] 切平台后分类 URL 里的平台参数**真的变了**（不是缓存里的旧值）

**搜索 / 详情 / 目录 / 正文**

- [ ] `ruleSearch.bookList` 在**真实 HTML** 上命中（拉一次真实页面验，别只看源码）
- [ ] `ruleExplore` 补上了（别依赖引擎的 `ruleSearch` 兜底）
- [ ] `ruleBookInfo` 各字段独立求值，没有共用一个上下文
- [ ] `ruleToc.chapterUrl` 非空
- [ ] 需要 JS 渲染的正文 ⇒ `useWebView` ⇒ 宿主渲染委托已接
- [ ] 未解锁时**主动交白卷**（返回空而不是报错）

**登录**

- [ ] 主「登录」按钮能跑 `loginUrl`（形态 ② 别漏）
- [ ] 内置浏览器登录后**点「关闭」**（下滑关闭不同步 cookie）
- [ ] action 依赖的函数都在 `loginUrl` 或 `jsLib` 里（否则 ReferenceError ⇒ 静默失败）
- [ ] `sessionid` / `sessionid_ss` 两种键名都认
- [ ] 令牌写进**书源变量**，没写进站方变量那一格

**工程**

- [ ] `jsLib` 顶层符号都带**前缀**（§6 铁律 2）
- [ ] 变量分三套，没混写
- [ ] 构建器**连跑两次 ⇒ 输出字节一致**（幂等）

---

## 11. 静默失效速查表

| 症状 | 最可能的原因 |
|---|---|
| 发现页「0 个分类」 | `exploreUrl` 抛错（薄壳没 `typeof` 兜底）/ 站方门禁未解锁 |
| 有分类但**没有筛选栏** | 站方输出的是 `type:"select"` 项 ⇒ 检查 §8.2 |
| 筛选点了没反应 | 宿主没传 `infoMap` / action 的函数不在作用域 |
| 筛选点了下拉框不重绘 | action 少写 `infoMap.put(...)`（§8.3 第 ④ 步） |
| 切平台后筛选被重置 | 令牌写进了站方变量那一格（§6 铁律 1） |
| 书单 0 本（分类有） | `ruleExplore` 不匹配 / **线路变量指向已挂线路**（§8.4） |
| 详情字段整片为空 | `result` 是裸对象 ⇒ `String(result)` = `[object Object]`（§9） |
| 目录 0 章 | `ruleToc.chapterUrl` 为空 |
| 正文空白 | 要 `useWebView` 但宿主没实现渲染委托 |
| 登录点了没反应 | 缺「主登录按钮」那条路 / action 依赖的函数不在作用域（§7.1） |
| 登录完还是未登录 | ① 走了系统浏览器（cookie 读不回来）② 下滑关掉了内置浏览器 ③ 只认 `sessionid` 没认 `sessionid_ss`（§7.3） |
| 重启后 token 没了 | token 写在站方变量 / 登录信息那一格，被宿主整格覆盖冲掉（§6） |
| 换台后请求 401 | 该用 `loginHeader`（map 形态）而不是 `loginUrl` 里塞 Cookie 字符串（§7.4） |
| 页脚「这一页慢慢读」类的装饰乱入正文 | 那是**主题的装饰层**，不是你的规则抓错了 |

---

## 12. 附录

### 12.1 最小骨架（复制就能改）

```jsonc
{
  "bookSourceUrl": "com.example.demo",
  "bookSourceName": "示例源",
  "bookSourceType": 0,
  "enabled": true,
  "enabledExplore": true,
  "enabledCookieJar": true,
  "header": "{\"User-Agent\":\"Mozilla/5.0 (Linux; Android 12) Mobile\"}",
  "exploreUrl": "[{\"title\":\"推荐\",\"url\":\"https://host/api/rank?page={{page}}\"}]",
  "searchUrl": "https://host/api/search?q={{key}}&page={{page}}",
  "ruleExplore": { "bookList": "$.data[*]", "name": "$.name", "author": "$.author", "bookUrl": "$.id" },
  "ruleSearch":  { "bookList": "$.data[*]", "name": "$.name", "author": "$.author", "bookUrl": "$.id" },
  "ruleBookInfo":{ "name": "$.name", "author": "$.author", "tocUrl": "$.tocUrl" },
  "ruleToc":     { "chapterList": "$.chs[*]", "chapterName": "$.t", "chapterUrl": "$.u" },
  "ruleContent": { "content": "$.text" }
}
```

### 12.2 签名算法常见套路

| 要做的事 | 用什么 |
|---|---|
| MD5 | `java.md5Encode(str)` / `java.md5Encode16(str)` |
| SHA 系列 | `java.digestHex('SHA-256', bytes)` |
| HMAC | `java.HMacHex('HmacSHA256', keyBytes, dataBytes)` |
| AES | `java.createSymmetricCrypto(...)` 或 `java.encrypt(...)` |
| Base64 | `java.base64Encode(bytes)` / `java.base64Decode(str)` |
| 十六进制 | `java.hexEncodeToString(bytes)` / `java.hexDecodeToString(str)` |
| GBK 编码 | `java.utf8ToGbk(str)` |
| 设备号 | `java.deviceID()` / `java.androidId()` |

⭐ 站方常把签名写成 `,{"headers":{...}}` 后缀挂在 URL 后面 ⇒ 引擎会解析并带上这些头。

### 12.3 相关文档

- `docs/书源适配手册-规则.md` —— 只讲「适配哪些规则」，从安卓 Legado 迁过来时看它
- `docs/书源支持层设计.md` —— 宿主侧的 7 条契约（改 App 的人看）
- `docs/NovelHub聚合小说-书源设计.md` —— 一个真实聚合源的完整设计（实例参考）
- `docs/AnalyzeRule语义对照-栖阅规格vs两个引擎.md` —— 规则语义逐条对照

### 12.4 排错入口

App 内：**书源详情 → 诊断**（`explain` / `explore` / `toc` / `content` 四条探针）
＋ **引擎日志**面板（站方 `java.log(...)` 的输出会进这里）。

⇒ **先看引擎日志，再看探针**：99% 的「静默失效」在日志里都有第一现场。
