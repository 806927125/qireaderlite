#!/usr/bin/env bash
# ============================================================
# 变异测试：青少年模式 + 生词本
#
#   ① 密码只查位数不查数字      ② 密码哈希直接存明文
#   ③ 上限不夹取                ④ 到上限不拦
#   ⑤ 生词去重分大小写          ⑥ 新词不加到最前
#   ⑦ 生词不截断（超长全留）
#
# 每一种改坏都必须让探针变红 ⇒ 否则那条断言是摆设
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

TMP="$(mktemp -d)"
SRC1="QiReaderLite/Core/TeenMode.swift"
SRC2="QiReaderLite/Core/VocabStore.swift"
cp "$SRC1" "$TMP/tm.bak"
cp "$SRC2" "$TMP/vs.bak"
restore() { cp "$TMP/tm.bak" "$SRC1"; cp "$TMP/vs.bak" "$SRC2"; }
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
  cp test/teen-vocab-test.swift "$TMP/b/main.swift"
  if ! "$SWIFTC" -O "$TMP/b/main.swift" QiReaderLite/Core/TeenMode.swift QiReaderLite/Core/VocabStore.swift QiReaderLite/Core/CompatSignature.swift -o "$TMP/b/t" > "$TMP/b/err.txt" 2>&1; then
    echo "     （编译失败）"; sed -n 1,6p "$TMP/b/err.txt" | sed 's/^/     /'; return 2
  fi
  "$TMP/b/t" > "$TMP/b/out.txt" 2>&1
  return $?
}

echo "=== 变异测试：青少年模式 + 生词本 ==="
echo "▶ [①] 基线"
if build_and_run; then ok 0 "基线：探针通过"; else ok 1 "基线：探针本来就不绿"; tail -20 "$TMP/b/out.txt" | sed 's/^/     /'; exit 1; fi

echo "▶ [②] 变异 A：密码只查位数不查数字"
python3 - <<'PY'
p='QiReaderLite/Core/TeenMode.swift'
s=open(p).read()
s=s.replace('pin.count == 4 && pin.allSatisfy { $0.isASCII && $0.isNumber }','pin.count == 4 // mutated: 不查数字')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 A 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 A 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [③] 变异 B：密码哈希直接存明文"
python3 - <<'PY'
p='QiReaderLite/Core/TeenMode.swift'
s=open(p).read()
s=s.replace('CompatSignature.hex(CompatSignature.sha256(Array((salt + pin).utf8)))','pin // mutated: 存明文')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 B 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 B 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [④] 变异 C：上限不夹取"
python3 - <<'PY'
p='QiReaderLite/Core/TeenMode.swift'
s=open(p).read()
s=s.replace('return max(minLimit, min(maxLimit, raw))','return raw // mutated: 不夹取')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 C 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 C 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑤] 变异 D：到上限也不拦"
python3 - <<'PY'
p='QiReaderLite/Core/TeenMode.swift'
s=open(p).read()
s=s.replace('return left > 0 ? nil : "','return nil // mutated: 不拦 "')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 D 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 D 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑥] 变异 E：生词去重分大小写"
python3 - <<'PY'
p='QiReaderLite/Core/VocabStore.swift'
s=open(p).read()
s=s.replace('a.compare(b, options: [.caseInsensitive]) == .orderedSame','a == b // mutated: 分大小写')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 E 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 E 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑦] 变异 F：新词不加到最前（追加到末尾）"
python3 - <<'PY'
p='QiReaderLite/Core/VocabStore.swift'
s=open(p).read()
s=s.replace('time: time), at: 0)','time: time), at: list.count) // mutated')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 F 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 F 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑧] 变异 G：生词不截断（超长全留）"
python3 - <<'PY'
p='QiReaderLite/Core/VocabStore.swift'
s=open(p).read()
s=s.replace('return s.count > cap ? String(s.prefix(cap)) : s','return s // mutated: 不截断')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 G 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 G 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑨] 复原后必须恢复绿"
if build_and_run; then ok 0 "复原后探针恢复绿"; else ok 1 "复原后探针仍红"; fi

echo
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
