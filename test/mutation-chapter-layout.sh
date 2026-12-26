#!/usr/bin/env bash
# ============================================================
# 变异测试：章节整理（排序 / 合并 / 拆分 / 刷新对齐 / 进度迁移）
#
#   ① 合并不要求连续          ② 反转不反（原样）
#   ③ 按数字排序退化成原序      ④ 进度不迁移（夹回旧下标）
#   ⑤ 刷新对齐：反转布局新章仍追加到末尾
#
# 每一种改坏都必须让探针变红 ⇒ 否则那条断言是摆设
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

TMP="$(mktemp -d)"
SRC="QiReaderLite/Core/ChapterLayout.swift"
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
  cp test/chapter-layout-test.swift "$TMP/b/main.swift"
  if ! "$SWIFTC" -O "$TMP/b/main.swift" QiReaderLite/Core/ChapterLayout.swift QiReaderLite/Core/Book.swift QiReaderLite/Core/AnalyzeUrl.swift -o "$TMP/b/t" > "$TMP/b/err.txt" 2>&1; then
    echo "     （编译失败）"; sed -n 1,6p "$TMP/b/err.txt" | sed 's/^/     /'; return 2
  fi
  "$TMP/b/t" > "$TMP/b/out.txt" 2>&1
  return $?
}

echo "=== 变异测试：章节整理 ==="
echo "▶ [①] 基线"
if build_and_run; then ok 0 "基线：探针通过"; else ok 1 "基线：探针本来就不绿"; tail -20 "$TMP/b/out.txt" | sed 's/^/     /'; exit 1; fi

echo "▶ [②] 变异 A：合并不要求连续"
python3 - <<'PY'
p='QiReaderLite/Core/ChapterLayout.swift'
s=open(p).read()
s=s.replace('guard last - first == sorted.count - 1 else { return nil }          // 必须连续','// mutated: 连续判据去掉')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 A 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 A 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [③] 变异 B：反转不反（原样返回）"
python3 - <<'PY'
p='QiReaderLite/Core/ChapterLayout.swift'
s=open(p).read()
s=s.replace('for (k, slot) in slots.enumerated() { out[slot] = plain[plain.count - 1 - k] }','for (k, slot) in slots.enumerated() { out[slot] = plain[k] } // mutated')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 B 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 B 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [④] 变异 C：按数字排序退化成原序"
python3 - <<'PY'
p='QiReaderLite/Core/ChapterLayout.swift'
s=open(p).read()
s=s.replace('let sorted = items.sorted { a, b in a.key != b.key ? a.key < b.key : a.pos < b.pos }','let sorted = items.sorted { a, b in a.pos < b.pos } // mutated')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 C 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 C 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑤] 变异 D：进度不迁移（直接夹旧下标）"
python3 - <<'PY'
p='QiReaderLite/Core/ChapterLayout.swift'
s=open(p).read()
s=s.replace('if let i = plainIndex(of: oldPlain[clamped].url, in: new) { return i }','// mutated: 不按 url 找新位置')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 D 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 D 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑥] 变异 E：反转布局的新章仍追加到末尾"
python3 - <<'PY'
p='QiReaderLite/Core/ChapterLayout.swift'
s=open(p).read()
s=s.replace('out = reversed ? (Array(fresh.reversed()) + out) : (out + fresh)','out = out + fresh // mutated: 反转布局也追加末尾')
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
