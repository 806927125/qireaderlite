#!/usr/bin/env bash
# ============================================================
# 变异测试：规则库安全网（灰度 / 按源开关 / 单条禁用 / 签名校验）
#
#   ① 把「单条禁用」判据去掉   ② 把「按源关闭」判据去掉
#   ③ 把「签名校验」改成永远放过 ④ 把「灰度命中」改成永远命中
#
# 每一种改坏都必须让探针变红 ⇒ 否则那条断言是摆设
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
SRC="QiReaderLite/Core/SourceCompat.swift"
cp "$SRC" "$TMP/src.bak"
restore() { cp "$TMP/src.bak" "$SRC"; }
trap 'restore; rm -rf "$TMP"' EXIT

SWIFTC=""
for c in /workspace/.toolchain/swift-6.3-RELEASE-ubuntu22.04/usr/bin/swiftc /workspace/.toolchain/swift/usr/bin/swiftc "$(command -v swiftc || true)"; do
  [ -x "$c" ] && SWIFTC="$c" && break
done
if [ -z "$SWIFTC" ]; then echo "⚠️ 没找到 swiftc ⇒ 跳过"; exit 0; fi
export LD_LIBRARY_PATH="/workspace/.toolchain/swift-6.3-RELEASE-ubuntu22.04/usr/lib/swift/linux:${LD_LIBRARY_PATH:-}"

pass=0; fail=0
ok() { if [ "$1" = "0" ]; then pass=$((pass+1)); echo "  ✓ $2"; else fail=$((fail+1)); echo "  ✗ $2"; fi; }

build_and_run() {
  mkdir -p "$TMP/b"
  cp test/compat-safety-test.swift "$TMP/b/main.swift"
  if ! "$SWIFTC" -O "$TMP/b/main.swift" QiReaderLite/Core/SourceCompat.swift QiReaderLite/Core/CompatSignature.swift -o "$TMP/b/t" > "$TMP/b/err.txt" 2>&1; then
    echo "     （编译失败）"; sed -n 1,6p "$TMP/b/err.txt" | sed 's/^/     /'; return 2
  fi
  "$TMP/b/t" > "$TMP/b/out.txt" 2>&1
  return $?
}

echo "=== 变异测试：规则库安全网 ==="
echo "▶ [①] 基线"
if build_and_run; then ok 0 "基线：探针通过"; else ok 1 "基线：探针本来就不绿"; tail -20 "$TMP/b/out.txt" | sed 's/^/     /'; exit 1; fi

echo "▶ [②] 变异 A：去掉「单条禁用」判据"
python3 - <<'PY'
p='QiReaderLite/Core/SourceCompat.swift'
s=open(p).read()
s=s.replace('if disabledEntryIDs.contains(entry.id) { return .disabledByUser }','// mutated: 单条禁用判据去掉')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 A 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 A 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [③] 变异 B：去掉「按源关闭」判据"
python3 - <<'PY'
p='QiReaderLite/Core/SourceCompat.swift'
s=open(p).read()
s=s.replace('if disabledSourceURLs.contains(sourceURL) { return .sourceOff }','// mutated: 按源关闭判据去掉')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 B 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 B 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [④] 变异 C：签名校验永远放过"
python3 - <<'PY'
p='QiReaderLite/Core/SourceCompat.swift'
s=open(p).read()
s=s.replace('guard entry.isSigned else { return true }\n        return CompatSignature.verify(entry.signature, entry.canonical)','return true // mutated: 签名永远放过')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 C 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 C 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑤] 变异 D：灰度永远命中"
python3 - <<'PY'
p='QiReaderLite/Core/SourceCompat.swift'
s=open(p).read()
s=s.replace('return grayBucket(id: id, url: url) < p','return true // mutated: 灰度永远命中')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 D 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 D 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑥] 复原后必须恢复绿"
if build_and_run; then ok 0 "复原后探针恢复绿"; else ok 1 "复原后探针仍红"; fi

echo
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
