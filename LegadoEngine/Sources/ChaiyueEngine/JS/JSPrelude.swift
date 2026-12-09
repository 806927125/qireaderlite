#if canImport(JavaScriptCore) && !os(Linux)
import Foundation

/// 预置脚本：在 JavaScriptCore 中模拟书源常用的 Rhino/Java 能力
enum JSPrelude {
    /// 基础垫片（在注入 java/source 等对象之前执行）
    static let source = #"""
    (function (g) {
      function def(proto, name, fn) {
        if (Object.prototype.hasOwnProperty.call(proto, name)) return;
        Object.defineProperty(proto, name, { value: fn, writable: true, configurable: true, enumerable: false });
      }
      // Java List 风格
      def(Array.prototype, 'size', function () { return this.length; });
      def(Array.prototype, 'get', function (i) { return this[i]; });
      def(Array.prototype, 'isEmpty', function () { return this.length === 0; });
      def(Array.prototype, 'add', function (a, b) {
        if (arguments.length > 1) { this.splice(a, 0, b); } else { this.push(a); }
        return true;
      });
      def(Array.prototype, 'addAll', function (list) { for (var i = 0; i < list.length; i++) this.push(list[i]); return true; });
      def(Array.prototype, 'contains', function (x) { return this.indexOf(x) >= 0; });
      def(Array.prototype, 'toArray', function () { return this.slice(); });
      def(Array.prototype, 'first', function () { return this[0]; });
      def(Array.prototype, 'last', function () { return this[this.length - 1]; });
      // jsoup Elements 风格
      def(Array.prototype, 'text', function () {
        return this.map(function (e) { return e && typeof e.text === 'function' ? e.text() : String(e); }).join(' ');
      });
      def(Array.prototype, 'attr', function (k) {
        for (var i = 0; i < this.length; i++) {
          var e = this[i];
          if (e && typeof e.hasAttr === 'function' && e.hasAttr(k)) return e.attr(k);
        }
        return '';
      });
      def(Array.prototype, 'select', function (css) {
        var out = [];
        this.forEach(function (e) { if (e && typeof e.select === 'function') out.push.apply(out, e.select(css)); });
        return out;
      });
      def(Array.prototype, 'html', function () {
        return this.map(function (e) { return e && typeof e.html === 'function' ? e.html() : String(e); }).join('\n');
      });
      def(Array.prototype, 'outerHtml', function () {
        return this.map(function (e) { return e && typeof e.outerHtml === 'function' ? e.outerHtml() : String(e); }).join('\n');
      });
      def(Array.prototype, 'eachText', function () {
        return this.map(function (e) { return e && typeof e.text === 'function' ? e.text() : String(e); });
      });
      // Java String 风格
      def(String.prototype, 'equals', function (o) { return String(this) === String(o); });
      def(String.prototype, 'equalsIgnoreCase', function (o) { return String(this).toLowerCase() === String(o).toLowerCase(); });
      def(String.prototype, 'isEmpty', function () { return this.length === 0; });
      def(String.prototype, 'contains', function (s) { return this.indexOf(String(s)) >= 0; });
      def(String.prototype, 'matches', function (re) { return new RegExp('^(?:' + re + ')$').test(String(this)); });

      // 带 Java Map 方法的对象
      g.__makeJavaMap = function (obj) {
        if (obj == null) return obj;
        function m(name, fn) { Object.defineProperty(obj, name, { value: fn, writable: true, configurable: true, enumerable: false }); }
        m('get', function (k) { var v = obj[k]; return v === undefined ? null : v; });
        m('getOrDefault', function (k, d) { return Object.prototype.hasOwnProperty.call(obj, k) ? obj[k] : d; });
        m('put', function (k, v) { var old = obj[k]; obj[k] = v; return old === undefined ? null : old; });
        m('putAll', function (o) { for (var k in o) obj[k] = o[k]; });
        m('containsKey', function (k) { return Object.prototype.hasOwnProperty.call(obj, k); });
        m('remove', function (k) { var old = obj[k]; delete obj[k]; return old === undefined ? null : old; });
        m('keySet', function () { return Object.keys(obj); });
        m('values', function () { return Object.keys(obj).map(function (k) { return obj[k]; }); });
        m('size', function () { return Object.keys(obj).length; });
        m('isEmpty', function () { return Object.keys(obj).length === 0; });
        m('entrySet', function () {
          return Object.keys(obj).map(function (k) {
            return { getKey: function () { return k; }, getValue: function () { return obj[k]; }, key: k, value: obj[k] };
          });
        });
        return obj;
      };

      g.console = {
        log: function () { java.log(Array.prototype.join.call(arguments, ' ')); },
        info: function () { java.log(Array.prototype.join.call(arguments, ' ')); },
        warn: function () { java.log(Array.prototype.join.call(arguments, ' ')); },
        error: function () { java.log(Array.prototype.join.call(arguments, ' ')); },
        debug: function () {}
      };
    })(this);
    """#

    /// Java 类垫片（依赖 `__native` 原生辅助函数）
    static let packages = #"""
    (function (g) {
      var N = g.__native;
      function def(proto, name, fn) {
        if (Object.prototype.hasOwnProperty.call(proto, name)) return;
        Object.defineProperty(proto, name, { value: fn, writable: true, configurable: true, enumerable: false });
      }
      def(String.prototype, 'getBytes', function (cs) { return N.strToBytes(String(this), cs ? String(cs) : 'UTF-8'); });

      // 直接调用返回原始字符串（被 JavaImporter 导入后会遮蔽全局 String），new 调用返回 String 对象
      function JString(a, b) {
        var s;
        if (arguments.length === 0) {
          s = '';
        } else if (a != null && typeof a === 'object' && typeof a.length === 'number' && !(a instanceof String)) {
          s = N.bytesToStr(Array.prototype.slice.call(a), b ? String(b) : 'UTF-8');
        } else {
          s = String(a);
        }
        return new.target ? new String(s) : s;
      }
      JString.prototype = String.prototype;
      JString.fromCharCode = String.fromCharCode;
      JString.fromCodePoint = String.fromCodePoint;
      JString.raw = String.raw;
      JString.valueOf = function (v) { return String(v); };
      JString.format = function (fmt) {
        var args = Array.prototype.slice.call(arguments, 1), i = 0;
        return String(fmt).replace(/%(\d+\$)?[-#+ 0,(]*\d*(?:\.\d+)?([sdfxXc%])/g, function (all, pos, t) {
          if (t === '%') return '%';
          var v = pos ? args[parseInt(pos) - 1] : args[i++];
          if (t === 'd') return String(Math.trunc(Number(v)));
          if (t === 'x') return (Number(v) >>> 0).toString(16);
          if (t === 'X') return (Number(v) >>> 0).toString(16).toUpperCase();
          return String(v);
        });
      };
      JString.join = function (sep, list) { return Array.prototype.slice.call(list).join(sep); };

      function JStringBuilder(init) {
        var s = init == null ? '' : String(init);
        return {
          append: function (x) { s += String(x); return this; },
          toString: function () { return s; },
          length: function () { return s.length; },
          reverse: function () { s = s.split('').reverse().join(''); return this; },
          insert: function (i, x) { s = s.slice(0, i) + String(x) + s.slice(i); return this; },
          setLength: function (n) { s = s.slice(0, n); },
          charAt: function (i) { return s.charAt(i); }
        };
      }

      var System = {
        arraycopy: function (src, sp, dest, dp, len) { for (var i = 0; i < len; i++) dest[dp + i] = src[sp + i]; },
        currentTimeMillis: function () { return Date.now(); },
        nanoTime: function () { return Date.now() * 1e6; },
        getProperty: function () { return null; },
        lineSeparator: function () { return '\n'; }
      };
      var Thread = { sleep: function (ms) { N.sleep(Number(ms) || 0); } };
      function pad(a, n) { while (a.length < n) a.push(0); return a; }
      var Arrays = {
        copyOf: function (a, n) { return pad(Array.prototype.slice.call(a, 0, n), n); },
        copyOfRange: function (a, s, e) { return pad(Array.prototype.slice.call(a, s, e), e - s); },
        toString: function (a) { return '[' + Array.prototype.join.call(a, ', ') + ']'; },
        equals: function (a, b) {
          if (a.length !== b.length) return false;
          for (var i = 0; i < a.length; i++) if (a[i] !== b[i]) return false;
          return true;
        },
        fill: function (a, v) { for (var i = 0; i < a.length; i++) a[i] = v; },
        asList: function () { return Array.prototype.slice.call(arguments.length === 1 && Array.isArray(arguments[0]) ? arguments[0] : arguments); }
      };
      var Integer = {
        parseInt: function (s, r) { return parseInt(s, r || 10); },
        valueOf: function (s, r) { return parseInt(s, r || 10); },
        toHexString: function (n) { return (Number(n) >>> 0).toString(16); },
        toBinaryString: function (n) { return (Number(n) >>> 0).toString(2); },
        toString: function (n, r) { return Number(n).toString(r || 10); },
        MAX_VALUE: 2147483647, MIN_VALUE: -2147483648
      };
      var JLong = {
        parseLong: function (s, r) { return parseInt(s, r || 10); },
        valueOf: function (s) { return Number(s); },
        toString: function (n, r) { return Number(n).toString(r || 10); },
        toHexString: function (n) { return Number(n).toString(16); }
      };
      var JDouble = { parseDouble: function (s) { return parseFloat(s); }, valueOf: function (s) { return parseFloat(s); } };
      var JBoolean = { parseBoolean: function (s) { return String(s).toLowerCase() === 'true'; } };
      var UUID = { randomUUID: function () { return { toString: function () { return java.randomUUID(); } }; } };
      // 普通对象加 Map 方法，传给原生接口时按对象读取
      function JHashMap(init) {
        var obj = {};
        if (init) for (var k in init) obj[k] = init[k];
        return g.__makeJavaMap(obj);
      }

      function SecretKeySpec(key, alg) {
        return { key: key, algorithm: String(alg), getEncoded: function () { return key; }, getAlgorithm: function () { return String(alg); } };
      }
      function IvParameterSpec(iv) { return { iv: iv, getIV: function () { return iv; } }; }
      function GCMParameterSpec(tLen, iv) { return { tLen: tLen, iv: iv, getIV: function () { return iv; }, getTLen: function () { return tLen; } }; }
      var Cipher = {
        ENCRYPT_MODE: 1, DECRYPT_MODE: 2,
        getInstance: function (transformation) {
          return {
            transformation: String(transformation), opmode: 0, key: null, iv: null, tLen: 128, aad: [], buf: [],
            init: function (mode, key, spec) {
              this.opmode = mode;
              this.key = key && key.key !== undefined ? key.key : key;
              if (spec) {
                this.iv = spec.iv !== undefined ? spec.iv : spec;
                if (spec.tLen) this.tLen = spec.tLen;
              }
            },
            updateAAD: function (a) { this.aad = this.aad.concat(Array.prototype.slice.call(a)); },
            update: function (d) { this.buf = this.buf.concat(Array.prototype.slice.call(d)); return []; },
            doFinal: function (d) {
              var data = this.buf.concat(d ? Array.prototype.slice.call(typeof d === 'string' ? N.strToBytes(d, 'UTF-8') : d) : []);
              this.buf = [];
              return N.cipher(this.transformation, this.opmode, this.key, this.iv, this.tLen, this.aad, data);
            },
            getIV: function () { return this.iv; }
          };
        }
      };
      var MessageDigest = {
        getInstance: function (alg) {
          var buf = [];
          return {
            update: function (b) {
              if (typeof b === 'string') b = N.strToBytes(b, 'UTF-8');
              buf = buf.concat(Array.prototype.slice.call(b));
            },
            digest: function (b) {
              if (b !== undefined) this.update(b);
              var r = N.digest(String(alg), buf);
              buf = [];
              return r;
            },
            reset: function () { buf = []; }
          };
        }
      };
      var Mac = {
        getInstance: function (alg) {
          var key = null, buf = [];
          return {
            init: function (k) { key = k && k.key !== undefined ? k.key : k; },
            update: function (b) {
              if (typeof b === 'string') b = N.strToBytes(b, 'UTF-8');
              buf = buf.concat(Array.prototype.slice.call(b));
            },
            doFinal: function (b) {
              if (b !== undefined) this.update(b);
              var r = N.hmac(String(alg), key, buf);
              buf = [];
              return r;
            }
          };
        }
      };
      var Base64 = {
        DEFAULT: 0, NO_PADDING: 1, NO_WRAP: 2, CRLF: 4, URL_SAFE: 8, NO_CLOSE: 16,
        encodeToString: function (b, f) { return N.base64Encode(typeof b === 'string' ? N.strToBytes(b, 'UTF-8') : Array.prototype.slice.call(b), f || 0); },
        encode: function (b, f) { return N.strToBytes(Base64.encodeToString(b, f), 'UTF-8'); },
        decode: function (s, f) {
          if (typeof s !== 'string') s = N.bytesToStr(Array.prototype.slice.call(s), 'UTF-8');
          return N.base64Decode(String(s), f || 0);
        }
      };
      var JBase64 = {
        getEncoder: function () {
          return {
            encodeToString: function (b) { return Base64.encodeToString(b, 2); },
            encode: function (b) { return Base64.encode(b, 2); }
          };
        },
        getDecoder: function () { return { decode: function (s) { return Base64.decode(s, 0); } }; },
        getMimeDecoder: function () { return { decode: function (s) { return Base64.decode(s, 0); } }; },
        getUrlEncoder: function () {
          return {
            encodeToString: function (b) { return Base64.encodeToString(b, 10); },
            withoutPadding: function () { return { encodeToString: function (b) { return Base64.encodeToString(b, 11); } }; }
          };
        },
        getUrlDecoder: function () { return { decode: function (s) { return Base64.decode(s, 8); } }; }
      };
      var URLEncoder = { encode: function (s, enc) { return N.urlEncode(String(s), enc ? String(enc) : 'UTF-8'); } };
      var URLDecoder = { decode: function (s, enc) { return N.urlDecode(String(s), enc ? String(enc) : 'UTF-8'); } };
      function JURL(spec, rel) {
        var href = rel !== undefined ? N.resolveURL(String(spec), String(rel)) : String(spec);
        var p = N.parseURL(href);
        if (!p) throw new Error('java.net.MalformedURLException: ' + href);
        // Rhino 会把 getter 暴露为同名属性，这里两种写法都支持
        return {
          protocol: p.protocol, host: p.host, port: p.port, path: p.path, query: p.query, ref: p.ref,
          authority: p.authority, file: p.query == null ? p.path : p.path + '?' + p.query,
          getProtocol: function () { return p.protocol; },
          getHost: function () { return p.host; },
          getPort: function () { return p.port; },
          getDefaultPort: function () { return p.protocol === 'https' ? 443 : 80; },
          getPath: function () { return p.path; },
          getQuery: function () { return p.query; },
          getRef: function () { return p.ref; },
          getAuthority: function () { return p.authority; },
          getFile: function () { return p.query == null ? p.path : p.path + '?' + p.query; },
          toString: function () { return href; },
          toExternalForm: function () { return href; }
        };
      }
      var StandardCharsets = { UTF_8: 'UTF-8', ISO_8859_1: 'ISO-8859-1', US_ASCII: 'US-ASCII', UTF_16: 'UTF-16', UTF_16LE: 'UTF-16LE', UTF_16BE: 'UTF-16BE' };
      var Charset = { forName: function (n) { return String(n); }, defaultCharset: function () { return 'UTF-8'; } };
      var Jsoup = {
        parse: function (html, base) { return N.jsoupParse(String(html), base ? String(base) : ''); },
        parseBodyFragment: function (html) { return N.jsoupParse(String(html), ''); },
        clean: function (html) { return String(html).replace(/<[^>]+>/g, ''); }
      };

      var HttpUrl = {
        parse: function (u) {
          var p = N.parseURL(String(u));
          if (!p || (p.protocol !== 'http' && p.protocol !== 'https')) return null;
          return {
            host: function () { return p.host; },
            scheme: function () { return p.protocol; },
            port: function () { return p.port > 0 ? p.port : (p.protocol === 'https' ? 443 : 80); },
            encodedPath: function () { return p.path; },
            query: function () { return p.query; },
            topPrivateDomain: function () { return N.topPrivateDomain(p.host); },
            toString: function () { return String(u); }
          };
        }
      };


      // ==========================================================================
      // ⭐⭐⭐⭐⭐ **Hutool 垫层（`Packages.cn.hutool.*`）**（2026-12-03）⭐⭐⭐⭐⭐
      //
      // ⚠️⚠️⚠️ **为什么必须补**（真机 build352 实证：登录页报
      //   `JS 错误：TypeError: undefined is not an object (evaluating 'Packages.cn.hutool')`）⭐⭐⭐⭐⭐
      //   · 站方（NovelHub 系）新版 jsLib 用了 `Packages.cn.hutool.crypto.SecureUtil.md5(...)` 这类调用
      //   · 引擎的 `Packages` 以前只有 okhttp3 / java / javax / android / org **五个前缀** ⇒ **没有 `cn`**
      //   · ⇒ `Packages.cn.hutool` 是 undefined ⇒ **不是个别方法失效，是整个 jsLib 求值中断**
      //   · ⇒ 站方的登录逻辑（`nhAuth` / 令牌 / 平台按钮）**全废** ⇒ 登录页只剩一张空壳
      //
      // ⭐ **不新造 Java 实现**：全部映射到引擎**已有**的原生能力（`__native` 的 digest/hmac/cipher/base64）
      //   ⇒ 加密结果与安卓一致 ⇒ 站方签名/令牌算得对
      //   （★ `Crypto.swift` 的 AES 密钥长度规则本就写明「与 Hutool 一致」⇒ 这层是同一套语义）
      //
      // ⭐⭐⭐ **未知 API 不许把整个 jsLib 打死**：站方可能调我们没实现的 Hutool 方法
      //   ⇒ 未知类 / 已知类里没有的方法 ⇒ 返回**空串**并在日志里点名（`java.log`）
      //   ⇒ 登录流程能继续跑完 ⇒ 日志里能看到「Hutool 未实现 xxx」⇒ 下次照着补即可
      // ==========================================================================
      var __hutoolWarned = {};
      function __hutoolWarn(at) {
        if (__hutoolWarned[at]) return;
        __hutoolWarned[at] = true;
        try {
          if (typeof java !== 'undefined' && java && typeof java.log === 'function') {
            java.log('轻阅提示：Hutool 未实现 ' + at);
          }
        } catch (e) {}
      }
      function __hHex(bytes) {
        var out = '';
        for (var i = 0; i < bytes.length; i++) {
          var b = bytes[i] & 0xff;
          out += (b < 16 ? '0' : '') + b.toString(16);
        }
        return out;
      }
      function __hBytes(v) {
        if (v == null) return [];
        if (typeof v === 'string') return N.strToBytes(v, 'UTF-8');
        if (typeof v.length === 'number') return Array.prototype.slice.call(v);
        return [];
      }
      function __hStr(v, cs) {
        if (v == null) return '';
        if (typeof v === 'string') return v;
        return N.bytesToStr(Array.prototype.slice.call(v), cs ? String(cs) : 'UTF-8');
      }
      function __hDigest(alg, v) { return N.digest(alg, __hBytes(v)); }
      function __hDigestHex(alg, v) { return __hHex(__hDigest(alg, v)); }
      function __hHmac(alg, key, v) { return N.hmac(alg, __hBytes(key), __hBytes(v)); }
      function __hHmacHex(alg, key, v) { return __hHex(__hHmac(alg, key, v)); }
      function __hB64Decode(text) {
        try { return N.base64Decode(String(text)); } catch (e) { return []; }
      }
      // Hutool 的 SymmetricCrypto：new SymmetricCrypto('AES', key) / .setIv / .encryptBase64 / .decryptStr
      function __hSymmetric(algorithm, key, iv) {
        var alg = algorithm ? String(algorithm) : 'AES';
        var keyBytes = key == null ? [] : __hBytes(key);
        var ivBytes = iv == null ? null : __hBytes(iv);
        function transformation() {
          var a = alg.toUpperCase();
          if (a.indexOf('/') < 0) a = a + '/ECB/PKCS5Padding';
          return a;
        }
        function crypt(data, encrypt) {
          try {
            return N.cipher(transformation(), encrypt ? 1 : 2, keyBytes, ivBytes, 128, [], __hBytes(data));
          } catch (e) {
            __hutoolWarn('cn.hutool.crypto.symmetric.SymmetricCrypto(' + alg + ')');
            return [];
          }
        }
        var api = {
          getAlgorithm: function () { return alg; },
          setKey: function (v) { keyBytes = __hBytes(v); return api; },
          setIv: function (v) { ivBytes = __hBytes(v); return api; },
          encrypt: function (data) { return crypt(data, true); },
          encryptBase64: function (data) { return N.base64Encode(crypt(data, true), 0); },
          encryptHex: function (data) { return __hHex(crypt(data, true)); },
          decrypt: function (data) {
            if (typeof data === 'string') return crypt(__hB64Decode(data), false);
            return crypt(data, false);
          },
          decryptStr: function (data) {
            if (typeof data === 'string') return __hStr(crypt(__hB64Decode(data), false), 'UTF-8');
            return __hStr(crypt(data, false), 'UTF-8');
          }
        };
        return api;
      }
      function HutoolSymmetricCrypto(algorithm, key, iv) { return __hSymmetric(algorithm, key, iv); }
      var HutoolSecureUtil = {
        md5: function (v) { return typeof v === 'string' ? __hDigestHex('MD5', v) : __hDigest('MD5', v); },
        sha1: function (v) { return typeof v === 'string' ? __hDigestHex('SHA1', v) : __hDigest('SHA1', v); },
        sha256: function (v) { return typeof v === 'string' ? __hDigestHex('SHA256', v) : __hDigest('SHA256', v); },
        sha512: function (v) { return typeof v === 'string' ? __hDigestHex('SHA512', v) : __hDigest('SHA512', v); },
        hmacMd5: function (key, v) { return typeof key === 'string' ? __hHmacHex('MD5', key, v) : __hHmac('MD5', key, v); },
        hmacSha1: function (key, v) { return typeof key === 'string' ? __hHmacHex('SHA1', key, v) : __hHmac('SHA1', key, v); },
        hmacSha256: function (key, v) { return typeof key === 'string' ? __hHmacHex('SHA256', key, v) : __hHmac('SHA256', key, v); },
        aes: function (key) { return __hSymmetric('AES', key, null); },
        des: function (key) { return __hSymmetric('DES', key, null); },
        desede: function (key) { return __hSymmetric('DESede', key, null); },
        urlEncode: function (s, cs) { return N.urlEncode(String(s), cs ? String(cs) : 'UTF-8'); },
        urlDecode: function (s, cs) { return N.urlDecode(String(s), cs ? String(cs) : 'UTF-8'); }
      };
      var HutoolDigestUtil = {
        md5: function (v) { return typeof v === 'string' ? __hDigestHex('MD5', v) : __hDigest('MD5', v); },
        md5Hex: function (v) { return __hDigestHex('MD5', v); },
        sha1: function (v) { return typeof v === 'string' ? __hDigestHex('SHA1', v) : __hDigest('SHA1', v); },
        sha1Hex: function (v) { return __hDigestHex('SHA1', v); },
        sha256: function (v) { return typeof v === 'string' ? __hDigestHex('SHA256', v) : __hDigest('SHA256', v); },
        sha256Hex: function (v) { return __hDigestHex('SHA256', v); },
        sha512: function (v) { return typeof v === 'string' ? __hDigestHex('SHA512', v) : __hDigest('SHA512', v); },
        sha512Hex: function (v) { return __hDigestHex('SHA512', v); },
        digest: function (alg, v) { return typeof v === 'string' ? __hDigestHex(alg, v) : __hDigest(alg, v); },
        digestHex: function (alg, v) { return __hDigestHex(alg, v); }
      };
      var HutoolBase64 = {
        encode: function (v) { return N.base64Encode(__hBytes(v), 0); },
        encodeStr: function (v) { return N.base64Encode(__hBytes(v), 0); },
        decode: function (v) { return __hB64Decode(__hStr(v)); },
        decodeStr: function (v) { return __hStr(__hB64Decode(__hStr(v)), 'UTF-8'); }
      };
      var HutoolStrUtil = {
        isBlank: function (s) { return s == null || String(s).replace(/^\s+|\s+$/g, '').length === 0; },
        isNotBlank: function (s) { return !HutoolStrUtil.isBlank(s); },
        isEmpty: function (s) { return s == null || String(s).length === 0; },
        isNotEmpty: function (s) { return !HutoolStrUtil.isEmpty(s); },
        trim: function (s) { return s == null ? null : String(s).replace(/^\s+|\s+$/g, ''); },
        emptyToDefault: function (s, d) { return HutoolStrUtil.isEmpty(s) ? d : s; },
        nullToDefault: function (s, d) { return s == null ? d : s; },
        format: function (fmt) { return JString.format.apply(null, arguments); },
        startsWith: function (s, p) { return String(s).indexOf(String(p)) === 0; },
        endsWith: function (s, p) {
          var t = String(s), q = String(p);
          return t.length >= q.length && t.lastIndexOf(q) === t.length - q.length;
        },
        join: function (sep, arr) { return Array.prototype.slice.call(arr).join(sep); },
        // ⭐⭐⭐⭐⭐ 2026-12-09 真机「番茄四合一」首页推荐等 4 个分类报 JSON Parse error: Unexpected EOF ⭐⭐⭐⭐⭐
        //   xGorgon 算签名要 StrUtil.reverse ⇒ 垫片没有 ⇒ 落 __hStub 返回空串 ⇒ parseInt(空,16)=NaN
        //   ⇒ X-Gorgon 全是垃圾 ⇒ 服务器回空体 ⇒ JSON.parse(空) 报 Unexpected EOF
        reverse: function (s) { return String(s == null ? '' : s).split('').reverse().join(''); },
        equals: function (a, b) { return String(a) === String(b); },
        equalsIgnoreCase: function (a, b) { return String(a).toLowerCase() === String(b).toLowerCase(); },
        contains: function (s, f) { return String(s).indexOf(String(f)) >= 0; },
        containsAny: function (s, arr) {
          var t = String(s);
          return Array.prototype.slice.call(arr).some(function (x) { return t.indexOf(String(x)) >= 0; });
        },
        sub: function (s, from, to) {
          var t = String(s);
          var a = from < 0 ? Math.max(t.length + from, 0) : from;
          var b = to == null ? t.length : (to < 0 ? Math.max(t.length + to, 0) : to);
          return t.substring(a, b);
        },
        subPre: function (s, n) { return HutoolStrUtil.sub(s, 0, n); },
        subSuf: function (s, n) { return n <= 0 ? '' : HutoolStrUtil.sub(s, String(s).length - n, String(s).length); },
        subAfter: function (s, sep) {
          var t = String(s), q = String(sep), i = t.indexOf(q);
          return i < 0 ? '' : t.substring(i + q.length);
        },
        subBefore: function (s, sep) {
          var t = String(s), i = t.indexOf(String(sep));
          return i < 0 ? t : t.substring(0, i);
        },
        replace: function (s, a, b) { return String(s).split(String(a)).join(String(b)); },
        split: function (s, sep) { return String(s).split(String(sep)); },
        splitTrim: function (s, sep) {
          return String(s).split(String(sep)).map(function (x) { return HutoolStrUtil.trim(x); })
            .filter(function (x) { return String(x).length > 0; });
        },
        upperFirst: function (s) { var t = String(s); return t.charAt(0).toUpperCase() + t.substring(1); },
        lowerFirst: function (s) { var t = String(s); return t.charAt(0).toLowerCase() + t.substring(1); },
        removePrefix: function (s, p) {
          var t = String(s), q = String(p);
          return t.indexOf(q) === 0 ? t.substring(q.length) : t;
        },
        removeSuffix: function (s, p) {
          var t = String(s), q = String(p);
          return t.length >= q.length && t.lastIndexOf(q) === t.length - q.length ? t.substring(0, t.length - q.length) : t;
        },
        repeat: function (s, n) { var out = ''; for (var i = 0; i < (Number(n) || 0); i++) out += String(s); return out; },
        padPre: function (s, len, pad) {
          var t = String(s), p = String(pad == null ? ' ' : pad);
          while (t.length < len) t = p + t;
          return t;
        },
        padAfter: function (s, len, pad) {
          var t = String(s), p = String(pad == null ? ' ' : pad);
          while (t.length < len) t = t + p;
          return t;
        },
        count: function (s, sub) {
          var t = String(s), q = String(sub);
          if (!q) return 0;
          var n = 0, i = 0;
          while ((i = t.indexOf(q, i)) >= 0) { n++; i += q.length; }
          return n;
        },
        nullToEmpty: function (s) { return s == null ? '' : String(s); },
        emptyToNull: function (s) { return HutoolStrUtil.isEmpty(s) ? null : s; },
        toString: function (o) { return o == null ? '' : String(o); }
      };
      var HutoolURLUtil = {
        encode: function (s) { return N.urlEncode(String(s), 'UTF-8'); },
        decode: function (s) { return N.urlDecode(String(s), 'UTF-8'); },
        queryToMap: function (query) {
          var out = {};
          String(query || '').replace(/^[?]/, '').split('&').forEach(function (kv) {
            if (!kv) return;
            var i = kv.indexOf('=');
            var k = i < 0 ? kv : kv.slice(0, i);
            var v = i < 0 ? '' : kv.slice(i + 1);
            out[decodeURIComponent(k)] = decodeURIComponent(v);
          });
          return out;
        }
      };
      var HutoolIdUtil = {
        uuid: function () { return java.randomUUID(); },
        fastSimpleUUID: function () { return java.randomUUID().replace(/-/g, '').toUpperCase(); },
        simpleUUID: function () { return java.randomUUID().replace(/-/g, '').toUpperCase(); }
      };
      var HutoolRandomUtil = {
        randomInt: function (max) { var n = Number(max) || 0; return n > 0 ? Math.floor(Math.random() * n) : 0; },
        randomInt2: function (min, max) {
          var a = Number(min) || 0, b = Number(max) || 0;
          return b > a ? a + Math.floor(Math.random() * (b - a)) : a;
        },
        randomString: function (n) {
          var len = Number(n) || 0, s = '', chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
          for (var i = 0; i < len; i++) s += chars.charAt(Math.floor(Math.random() * chars.length));
          return s;
        }
      };
      var HutoolDateUtil = {
        now: function () { return Date.now(); },
        date: function (ms) { return new Date(ms == null ? Date.now() : Number(ms)); },
        today: function () { return new Date(); },
        format: function (ms, pattern) {
          var t = ms == null ? Date.now() : Number(ms);
          if (!pattern) return java.timeFormat(t);
          var off = -new Date(t).getTimezoneOffset() * 60000;
          return java.timeFormatUTC(t, String(pattern), off);
        }
      };
      var HutoolFileUtil = {
        readUtf8String: function (path) { __hutoolWarn('cn.hutool.core.io.FileUtil.readUtf8String'); return ''; },
        readString: function (path, cs) { __hutoolWarn('cn.hutool.core.io.FileUtil.readString'); return ''; },
        exist: function (path) { __hutoolWarn('cn.hutool.core.io.FileUtil.exist'); return false; },
        writeString: function (path, text) { __hutoolWarn('cn.hutool.core.io.FileUtil.writeString'); return false; }
      };
      function __hPost(url, body) {
        try {
          var res = java.post(String(url), body == null ? '' : String(body));
          return res && typeof res.body === 'function' ? res.body() : String(res);
        } catch (e) { return ''; }
      }
      function __hRequest(method, url) {
        var text = '';
        return {
          header: function () { return this; },
          timeout: function () { return this; },
          body: function (v) { text = v; return this; },
          execute: function () {
            var out = method === 'GET' ? java.ajax(String(url)) : __hPost(url, text);
            return {
              body: function () { return out; },
              isOk: function () { return true; },
              status: function () { return 200; }
            };
          }
        };
      }
      var HutoolHttpUtil = {
        get: function (url) { return java.ajax(String(url)); },
        post: function (url, body) { return __hPost(url, body); },
        createGet: function (url) { return __hRequest('GET', url); },
        createPost: function (url) { return __hRequest('POST', url); }
      };
      var HutoolJsoupUtil = {
        clean: function (html) { return org.jsoup.Jsoup.clean(String(html)); },
        parse: function (html) { return org.jsoup.Jsoup.parse(String(html)); }
      };
      // 未知 API 的降级垫片：返回空串 + 日志点名（不许把整个 jsLib 打死）
      function __hStub(at) {
        if (typeof Proxy !== 'function') {
          var plain = function () { __hutoolWarn(at); return ''; };
          return plain;
        }
        var target = function () { __hutoolWarn(at); return ''; };
        return new Proxy(target, {
          get: function (t, prop) {
            if (typeof prop === 'symbol') return t[prop];
            if (prop === 'then') return undefined;
            if (prop === '__javaName') return t.__javaName;
            if (prop in t) return t[prop];
            return __hStub(at + '.' + String(prop));
          },
          apply: function (t, thisArg, args) { __hutoolWarn(at); return ''; }
        });
      }
      function __hProxy(at, obj) {
        if (typeof Proxy !== 'function') return obj;
        return new Proxy(obj, {
          get: function (t, prop) {
            if (typeof prop === 'symbol') return t[prop];
            if (prop === 'then') return undefined;
            if (prop === '__javaName') return t.__javaName;
            if (prop in t) return t[prop];
            return __hStub(at + '.' + String(prop));
          }
        });
      }
      // ⚠️ **每一层命名空间都要是代理**（2026-12-03 门禁实证）：
      //   只代理「类」不够 ⇒ `Packages.cn.hutool.crypto.NoSuchClass` 仍是 undefined
      //   ⇒ 站方换个版本调一个新类 ⇒ 又会「undefined is not an object」⇒ 白修
      var HutoolRaw = {
        crypto: __hProxy('cn.hutool.crypto', {
          SecureUtil: __hProxy('cn.hutool.crypto.SecureUtil', HutoolSecureUtil),
          digest: __hProxy('cn.hutool.crypto.digest', {
            DigestUtil: __hProxy('cn.hutool.crypto.digest.DigestUtil', HutoolDigestUtil)
          }),
          symmetric: __hProxy('cn.hutool.crypto.symmetric', {
            SymmetricCrypto: __hProxy('cn.hutool.crypto.symmetric.SymmetricCrypto', HutoolSymmetricCrypto),
            SymmetricAlgorithm: { AES: 'AES', DES: 'DES', DESede: 'DESede', TripleDES: 'DESede', SM4: 'SM4' }
          })
        }),
        core: __hProxy('cn.hutool.core', {
          util: __hProxy('cn.hutool.core.util', {
            Base64Util: __hProxy('cn.hutool.core.util.Base64Util', HutoolBase64),
            StrUtil: __hProxy('cn.hutool.core.util.StrUtil', HutoolStrUtil),
            URLUtil: __hProxy('cn.hutool.core.util.URLUtil', HutoolURLUtil),
            IdUtil: __hProxy('cn.hutool.core.util.IdUtil', HutoolIdUtil),
            RandomUtil: __hProxy('cn.hutool.core.util.RandomUtil', HutoolRandomUtil),
            DateUtil: __hProxy('cn.hutool.core.util.DateUtil', HutoolDateUtil),
            FileUtil: __hProxy('cn.hutool.core.util.FileUtil', HutoolFileUtil)
          }),
          codec: __hProxy('cn.hutool.core.codec', {
            Base64: __hProxy('cn.hutool.core.codec.Base64', HutoolBase64)
          }),
          io: __hProxy('cn.hutool.core.io', {
            FileUtil: __hProxy('cn.hutool.core.io.FileUtil', HutoolFileUtil)
          }),
          date: __hProxy('cn.hutool.core.date', {
            DateUtil: __hProxy('cn.hutool.core.date.DateUtil', HutoolDateUtil)
          })
        }),
        http: __hProxy('cn.hutool.http', {
          HttpUtil: __hProxy('cn.hutool.http.HttpUtil', HutoolHttpUtil)
        }),
        extra: __hProxy('cn.hutool.extra', {
          servlet: __hProxy('cn.hutool.extra.servlet', {
            JsoupUtil: __hProxy('cn.hutool.extra.servlet.JsoupUtil', HutoolJsoupUtil)
          })
        })
      };

      // ==========================================================================
      // ⭐⭐⭐⭐⭐ **java.util 容器垫层**（2026-12-04 真机：爱丽丝书屋（路三修）的 exploreUrl
      //   第 2 行 `new Packages.java.util.ArrayList()` ⇒
      //   `TypeError: undefined is not a constructor` ⇒ **整个 jsLib 求值中断**）⭐⭐⭐⭐⭐
      //
      // ⚠️ 原来 `java.util` 只有 Arrays / Base64 / UUID / Date / HashMap / LinkedHashMap
      //   ⇒ **没有 ArrayList / LinkedList / HashSet / Collections** ⇒ 站方一 `new` 就炸
      //
      // ⭐ **不新造 Java 语义**：直接返回**已经被第一段 prelude 补成 Java List 的 JS 数组**
      //   （`size/get/isEmpty/add/addAll/contains/toArray` 那批都在 Array.prototype 上）
      //   ⇒ 站方既能 `list.add(x)` / `list.get(i)` / `list.size()`，也能当普通数组用（`length`/`[i]`）⭐⭐⭐
      //   ⇒ 只补 Array.prototype 上**没有**的那几个（set / remove / clear / 链表那几个 / iterator）
      //
      // ⭐⭐⭐ **未知类不许打死 jsLib**（与 Hutool 那层同一条原则）：
      //   `Packages.java.util.NoSuchClass` ⇒ 返回**可 new 的桩**（实例上任何方法都降级 + 日志点名）
      //   ⇒ 站方换个版本调个新类，**不至于整个 jsLib 挂掉** ⭐⭐⭐
      // ==========================================================================
      var __juWarned = {};
      function __juWarn(at) {
        if (__juWarned[at]) return;
        __juWarned[at] = true;
        try {
          if (typeof java !== 'undefined' && java && typeof java.log === 'function') {
            java.log('轻阅提示：java.util 未实现 ' + at);
          }
        } catch (e) {}
      }
      function __juArrayOf(c) {
        if (c == null) return [];
        if (Array.isArray(c)) return c;
        if (typeof c.toArray === 'function') { try { var t = c.toArray(); if (Array.isArray(t)) return t; } catch (e) {} }
        if (typeof c.size === 'function' && typeof c.get === 'function') {
          var out = []; var n = 0;
          try { n = c.size(); } catch (e) { n = 0; }
          for (var i = 0; i < n; i++) { try { out.push(c.get(i)); } catch (e) {} }
          return out;
        }
        try { return Array.prototype.slice.call(c); } catch (e) { return []; }
      }
      // ⚠️ **排序/反转必须先拷贝**（2026-12-04 门禁真跑抓到的真 bug）：
      //   `__juArrayOf` 对**数组**返回的是**同一个引用** ⇒ `c.clear()` 之后
      //   再从 `a` 回填 ⇒ `a` 已经是空的 ⇒ **结果被清空** ⭐⭐⭐
      function __juCopy(c) { var a = __juArrayOf(c); return Array.isArray(a) ? a.slice() : a; }
      function __juOwn(a, name, fn) {
        if (Object.prototype.hasOwnProperty.call(a, name)) return;
        Object.defineProperty(a, name, { value: fn, writable: true, configurable: true, enumerable: false });
      }
      function __juListApi(a) {
        __juOwn(a, 'set', function (i, v) { var old = a[i]; a[i] = v; return old; });
        __juOwn(a, 'remove', function (k) {
          if (typeof k === 'number') { if (k < 0 || k >= a.length) return null; return a.splice(k, 1)[0]; }
          var i = a.indexOf(k); if (i < 0) return false; a.splice(i, 1); return true;
        });
        __juOwn(a, 'clear', function () { a.length = 0; });
        __juOwn(a, 'addFirst', function (v) { a.unshift(v); });
        __juOwn(a, 'addLast', function (v) { a.push(v); });
        __juOwn(a, 'getFirst', function () { return a[0]; });
        __juOwn(a, 'getLast', function () { return a[a.length - 1]; });
        __juOwn(a, 'removeFirst', function () { return a.length ? a.shift() : null; });
        __juOwn(a, 'removeLast', function () { return a.length ? a.pop() : null; });
        __juOwn(a, 'lastIndexOf', function (v) { return a.lastIndexOf(v); });
        __juOwn(a, 'iterator', function () {
          var i = 0;
          return { hasNext: function () { return i < a.length; }, next: function () { return a[i++]; } };
        });
        __juOwn(a, 'subList', function (s, e) { return JArrayList(a.slice(s, e)); });
        return a;
      }
      function JArrayList(init) { return __juListApi(init == null ? [] : __juArrayOf(init)); }
      function JHashSet(init) {
        var a = [];
        function m(name, fn) { Object.defineProperty(a, name, { value: fn, writable: true, configurable: true, enumerable: false }); }
        m('add', function (v) { if (a.indexOf(v) >= 0) return false; a.push(v); return true; });
        m('addAll', function (c) {
          var it = __juArrayOf(c), n = 0;
          for (var i = 0; i < it.length; i++) if (a.indexOf(it[i]) < 0) { a.push(it[i]); n++; }
          return n > 0;
        });
        m('remove', function (v) { var i = a.indexOf(v); if (i < 0) return false; a.splice(i, 1); return true; });
        m('clear', function () { a.length = 0; });
        m('iterator', function () {
          var i = 0;
          return { hasNext: function () { return i < a.length; }, next: function () { return a[i++]; } };
        });
        if (init != null) { var it = __juArrayOf(init); for (var i = 0; i < it.length; i++) if (a.indexOf(it[i]) < 0) a.push(it[i]); }
        return a;
      }
      var JCollections = {
        emptyList: function () { return JArrayList([]); },
        emptySet: function () { return JHashSet([]); },
        emptyMap: function () { return JHashMap({}); },
        singletonList: function (v) { return JArrayList([v]); },
        addAll: function (c, arr) { var it = __juArrayOf(arr); for (var i = 0; i < it.length; i++) c.add(it[i]); return true; },
        sort: function (c, cmp) {
          var a = __juCopy(c);
          if (typeof cmp === 'function') a.sort(cmp); else a.sort();
          if (typeof c.clear === 'function' && typeof c.add === 'function') { c.clear(); for (var i = 0; i < a.length; i++) c.add(a[i]); }
          return c;
        },
        reverse: function (c) {
          var a = __juCopy(c).reverse();
          if (typeof c.clear === 'function' && typeof c.add === 'function') { c.clear(); for (var i = 0; i < a.length; i++) c.add(a[i]); }
          return c;
        }
      };
      // ⚠️ 未知类的桩必须**可 new**（`new Packages.java.util.Xxx()` 是最常见的写法）
      function __juStub(at) {
        if (typeof Proxy !== 'function') {
          var plain = function () { __juWarn(at); return {}; };
          return plain;
        }
        var inst = new Proxy({}, {
          get: function (t, prop) {
            if (typeof prop === 'symbol') return undefined;
            if (prop === 'then') return undefined;
            if (prop === 'toString') return function () { return at; };
            return __juStub(at + '.' + String(prop));
          }
        });
        var target = function () { __juWarn(at); };
        return new Proxy(target, {
          construct: function () { __juWarn(at); return inst; },
          apply: function () { __juWarn(at); return inst; },
          get: function (t, prop) {
            if (typeof prop === 'symbol') return t[prop];
            if (prop === 'then') return undefined;
            if (prop in t) return t[prop];
            return __juStub(at + '.' + String(prop));
          }
        });
      }
      function __juProxy(at, obj) {
        if (typeof Proxy !== 'function') return obj;
        return new Proxy(obj, {
          get: function (t, prop) {
            if (typeof prop === 'symbol') return t[prop];
            if (prop === 'then') return undefined;
            if (prop in t) return t[prop];
            return __juStub(at + '.' + String(prop));
          }
        });
      }

      var pkgs = {
        okhttp3: { HttpUrl: HttpUrl },
        // ⭐⭐⭐ **每一层都套 __juProxy**（2026-12-04 门禁实证）：只补已知类不够
        //   ⇒ 站方换个版本调 `Packages.java.util.NoSuchClass` 又是 undefined ⇒ 白修
        java: __juProxy('java', {
          lang: __juProxy('java.lang', {
            String: JString, StringBuilder: JStringBuilder, StringBuffer: JStringBuilder, System: System, Thread: Thread,
            Integer: Integer, Long: JLong, Double: JDouble, Boolean: JBoolean, Math: Math
          }),
          util: __juProxy('java.util', {
            Arrays: Arrays, Base64: JBase64, UUID: UUID, Date: Date, HashMap: JHashMap, LinkedHashMap: JHashMap,
            // ⭐⭐⭐⭐⭐ **2026-12-04 真机缺的就是这几个**（`new Packages.java.util.ArrayList()`）⭐⭐⭐⭐⭐
            ArrayList: JArrayList, LinkedList: JArrayList, Vector: JArrayList,
            HashSet: JHashSet, LinkedHashSet: JHashSet, TreeSet: JHashSet,
            Hashtable: JHashMap, TreeMap: JHashMap,
            Collections: JCollections
          }),
          net: { URLEncoder: URLEncoder, URLDecoder: URLDecoder, URL: JURL },
          nio: { charset: { StandardCharsets: StandardCharsets, Charset: Charset } },
          security: { MessageDigest: MessageDigest }
        }),
        javax: { crypto: { Cipher: Cipher, Mac: Mac, spec: { SecretKeySpec: SecretKeySpec, IvParameterSpec: IvParameterSpec, GCMParameterSpec: GCMParameterSpec } } },
        android: { util: { Base64: Base64 } },
        cn: { hutool: __hProxy('cn.hutool', HutoolRaw) },
        org: { jsoup: { Jsoup: Jsoup } }
      };
      (function tag(node, path) {
        for (var k in node) {
          var v = node[k];
          if (v == null) continue;
          if (/^[A-Z]/.test(k)) {
            try { Object.defineProperty(v, '__javaName', { value: k, enumerable: false, configurable: true }); } catch (e) {}
          } else if (typeof v === 'object') {
            tag(v, path + '.' + k);
          }
        }
      })(pkgs, '');
      g.Packages = pkgs;
      g.javax = pkgs.javax;
      g.org = pkgs.org;
      g.android = pkgs.android;
      g.cn = pkgs.cn;

      function importInto(target, args) {
        for (var i = 0; i < args.length; i++) {
          var c = args[i];
          if (c == null) continue;
          // ⭐⭐⭐⭐⭐ 2026-12-09 真机「七猫正文解密失败」的真凶 ⭐⭐⭐⭐⭐
        //   我们给 java / java.lang / java.util 套了 __juProxy（为修 Packages.java.util.ArrayList），
        //   Proxy 对未知属性返回【桩函数】⇒ c.__javaName 是 truthy 的函数 ⇒ 走这条就跳过了下面的 for-in
        //   ⇒ Base64 / Arrays / String 一个都没导入 ⇒ with(_javaImport) 里 ReferenceError ⇒ 解密失败。
        //   ⇒ 只认【字符串】的 __javaName，桩函数不算。
        if (typeof c.__javaName === 'string') { target[c.__javaName] = c; continue; }
          for (var k in c) target[k] = c[k];
        }
      }
      g.JavaImporter = function () {
        var imp = {};
        Object.defineProperty(imp, 'importClass', { value: function () { importInto(imp, arguments); }, enumerable: false });
        Object.defineProperty(imp, 'importPackage', { value: function () { importInto(imp, arguments); }, enumerable: false });
        importInto(imp, arguments);
        return imp;
      };
      g.importClass = function () { importInto(g, arguments); };
      g.importPackage = function () { importInto(g, arguments); };
    })(this);
    """#
}

#endif  // #if canImport(JavaScriptCore) && !os(Linux)
