#!/usr/bin/env bash
# ============================================================
# 变异测试：书内搜索（BookTextSearch）
#
#   ① 去掉不区分大小写        ② 片段不加后省略号
#   ③ 标题命中不算次数        ④ KB 格式化保留 0 位小数
#   ⑤ 片段不压换行
#
# 每一种改坏都必须让探针变红 ⇒ 否则那条断言是摆设
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

TMP="$(mktemp -d)"
SRC="QiReaderLite/Core/BookTextSearch.swift"
cp "$SRC" "$TMP/src.bak"
restore() { cp "$TMP/src.bak" "$SRC"; }
trap 'restore; rm -rf "$TMP"' EXIT

SWIFTC=""
for c in /workspace/.toolchain/swift-6.3-RELEASE-ubuntu22.04/usr/bin/swiftc /workspace/.toolchain/swift/usr/bin/swiftc "$(command -v swiftc || true)"; do
  [ -x "$c" ] && SWIFTC="$c" && break
done
if [ -z "$SWIFTC" ]; then echo "⚠️ 没找到 swiftc ⇒ 跳过"; exit 0; fi
export LD_LIBRARY_PATH="/workspace/.toolchain/swift/usr/lib/swift/linux:/workspace/.toolchain/swift-6.3-RELEASE-ubuntu22.04/usr/lib/swift/linux:${LD_LIBRARY_PATH:-}"

pass=0; fail=0
ok() { if [ "$1" = "0" ]; then pass=$((pass+1)); echo "  ✓ $2"; else fail=$((fail+1)); echo "  ✗ $2"; fi; }

build_and_run() {
  mkdir -p "$TMP/b"
  cp test/book-text-search-test.swift "$TMP/b/main.swift"
  if ! "$SWIFTC" -O "$TMP/b/main.swift" QiReaderLite/Core/BookTextSearch.swift -o "$TMP/b/t" > "$TMP/b/err.txt" 2>&1; then
    echo "     （编译失败）"; sed -n 1,6p "$TMP/b/err.txt" | sed 's/^/     /'; return 2
  fi
  "$TMP/b/t" > "$TMP/b/out.txt" 2>&1
  return $?
}

echo "=== 变异测试：书内搜索 ==="
echo "▶ [①] 基线"
if build_and_run; then ok 0 "基线：探针通过"; else ok 1 "基线：探针本来就不绿"; tail -20 "$TMP/b/out.txt" | sed 's/^/     /'; exit 1; fi

echo "▶ [②] 变异 A：去掉不区分大小写"
python3 - <<'PY'
p='QiReaderLite/Core/BookTextSearch.swift'
s=open(p).read()
s=s.replace('let r = ns.range(of: kw, options: [.caseInsensitive], range: NSRange(location: cursor, length: ns.length - cursor))','let r = ns.range(of: kw, options: [], range: NSRange(location: cursor, length: ns.length - cursor)) // mutated')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 A 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 A 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [③] 变异 B：片段不加后省略号"
python3 - <<'PY'
p='QiReaderLite/Core/BookTextSearch.swift'
s=open(p).read()
s=s.replace('if end < ns.length { s = s + "…" }','// mutated: 不加后省略号')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 B 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 B 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [④] 变异 C：标题命中不算次数"
python3 - <<'PY'
p='QiReaderLite/Core/BookTextSearch.swift'
s=open(p).read()
s=s.replace('count: res.count + (titleHit ? 1 : 0)))','count: res.count)) // mutated: 标题命中不算')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 C 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 C 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑤] 变异 D：KB 格式化只留 0 位小数"
python3 - <<'PY'
p='QiReaderLite/Core/BookTextSearch.swift'
s=open(p).read()
s=s.replace('if kb < 1024 { return String(format: "%.1f KB", kb) }','if kb < 1024 { return String(format: "%.0f KB", kb) } // mutated')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 D 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 D 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑥] 变异 E：片段不压换行"
python3 - <<'PY'
p='QiReaderLite/Core/BookTextSearch.swift'
s=open(p).read()
s=s.replace(r's = s.replacingOccurrences(of: "\n", with: " ")','// mutated: 不压换行')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 E 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 E 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑦] 复原后必须恢复绿"
if build_and_run; then ok 0 "复原后探针恢复绿"; else ok 1 "复原后探针仍红"; fi

echo
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
