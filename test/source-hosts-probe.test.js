// ⭐⭐⭐⭐⭐ **站方线路取法的 JS 探针**（2026-11-30）⭐⭐⭐⭐⭐
//
// ⚠️ **为什么单独立一个文件**：这段 JS 的**单一真相在 Swift 侧**
//   （`QiReaderLite/Core/LegadoEngineBackend.swift` 的 `sourceHostsScript`）
//   ⇒ 门禁**从 Swift 文件里把它抽出来真跑**（不复制一份到 JS ⇒ 不会漂）⭐⭐⭐⭐⭐
//
// ⚠️ **模拟的是 JSC 的语义**：jsLib 顶层的 `let`/`const` 是**全局词法绑定**
//   （**不是** `window` 的属性）⇒ 只能靠标识符解析取到 ⇒ 这里用 `vm` 的同一 context 复现 ⭐⭐⭐
//
// 用法：node test/source-hosts-probe.test.js（也可被别的门禁 import）

const vm = require('vm');
const fs = require('fs');
const path = require('path');

/** 从 Swift 源码里抽出 `sourceHostsScript` 的那段 JS（**单一真相 ⇒ 不复制**） */
function extractScript(root) {
  const p = path.join(root, 'QiReaderLite', 'Core', 'LegadoEngineBackend.swift');
  const src = fs.readFileSync(p, 'utf8');
  const m = src.match(/static let sourceHostsScript = """([\s\S]*?)"""/);
  if (!m) return null;
  // Swift 的多行字符串里首尾各有一行缩进 ⇒ 去掉每行的公共缩进
  const lines = m[1].replace(/^\n/, '').replace(/\n[ \t]*$/, '').split('\n');
  const indent = Math.min(...lines.filter(l => l.trim()).map(l => l.match(/^[ \t]*/)[0].length));
  return lines.map(l => l.slice(indent)).join('\n');
}

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log(`  ✓ ${m}`); }
  else { fail++; console.log(`  ✗ ${m}${extra ? '  → ' + extra : ''}`); }
};

/** 在一个 context 里先跑 jsLib，再跑取线路的脚本 ⇒ 返回解析后的数组 */
function runHosts(jsLib, script) {
  const ctx = vm.createContext({});
  vm.runInContext(jsLib, ctx);
  const raw = vm.runInContext(script, ctx);
  try { return JSON.parse(raw); } catch (e) { return null; }
}

module.exports = { extractScript, runHosts, stats: () => ({ pass, fail }) };

if (require.main === module) {
  const root = path.join(__dirname, '..');
  const script = extractScript(root);
  console.log('=== 站方线路取法（JS 探针）===');
  ok(!!script, '① 能从 Swift 源码抽出 sourceHostsScript（单一真相）');

  if (script) {
    // ① 顶层数组变量（UAA 四合一的真实形态）
    const a = runHosts('let hosts = ["uaa010.com", "uameta.ai", "uaa.com"];', script);
    ok(Array.isArray(a) && a.length === 3 && a[0] === 'uaa010.com',
       '① 顶层数组变量 hosts 能取到', JSON.stringify(a));

    // ② 顶层字符串变量（单线路）
    const b = runHosts('let host = "https://v1.example.com";', script);
    ok(Array.isArray(b) && b.length === 1 && b[0] === 'https://v1.example.com',
       '② 顶层字符串变量 host 能取到（⇒ 归一成数组）', JSON.stringify(b));

    // ③ 函数形态（书山聚合的真实形态）
    const c = runHosts('function getHosts() { return ["https://v1.x", "https://v2.x"]; }', script);
    ok(Array.isArray(c) && c.length === 2 && c[1] === 'https://v2.x',
       '③ 函数 getHosts() 能取到', JSON.stringify(c));

    // ④ 带前缀的函数名（书山适配版 ssh_getHosts）
    const d = runHosts('function ssh_getHosts() { return ["https://v3.x"]; }', script);
    ok(Array.isArray(d) && d.length === 1 && d[0] === 'https://v3.x',
       '④ 函数 ssh_getHosts() 能取到（适配版命名）', JSON.stringify(d));

    // ⑤ 取不到时必须返回空数组（不能抛、不能返回垃圾）
    const e = runHosts('let unrelated = 1;', script);
    ok(Array.isArray(e) && e.length === 0, '⑤ 取不到线路时返回空数组（不抛异常）', JSON.stringify(e));

    // ⑥ 非字符串元素要转成字符串（站方可能写数字）
    const f = runHosts('let hosts = ["a", 8080];', script);
    ok(Array.isArray(f) && f.length === 2 && f[1] === '8080',
       '⑥ 元素统一转字符串', JSON.stringify(f));
  }

  console.log(`\n通过 ${pass} / 失败 ${fail}`);
  process.exit(fail ? 1 : 0);
}
