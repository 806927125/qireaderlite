#!/usr/bin/env bash
# ============================================================
# 变异测试：书摘卡片文本 + 年度报告 / 每日目标
#
#   ① 书摘超长不截断          ② 空白不压成单空格
#   ③ 空书名不兜底「未命名」    ④ 目标值不过夹取（0 当目标）
#   ⑤ 最长连续不判「相邻」     ⑥ 最爱月份取成最少那个
#
# 每一种改坏都必须让探针变红 ⇒ 否则那条断言是摆设
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

TMP="$(mktemp -d)"
SRC1="QiReaderLite/Core/QuoteCard.swift"
SRC2="QiReaderLite/Core/ReadingReport.swift"
cp "$SRC1" "$TMP/qc.bak"
cp "$SRC2" "$TMP/rr.bak"
restore() { cp "$TMP/qc.bak" "$SRC1"; cp "$TMP/rr.bak" "$SRC2"; }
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
  cp test/quote-card-report-test.swift "$TMP/b/main.swift"
  if ! "$SWIFTC" -O "$TMP/b/main.swift" QiReaderLite/Core/QuoteCard.swift QiReaderLite/Core/ReadingReport.swift -o "$TMP/b/t" > "$TMP/b/err.txt" 2>&1; then
    echo "     （编译失败）"; sed -n 1,6p "$TMP/b/err.txt" | sed 's/^/     /'; return 2
  fi
  "$TMP/b/t" > "$TMP/b/out.txt" 2>&1
  return $?
}

echo "=== 变异测试：书摘卡片 + 年度报告/每日目标 ==="
echo "▶ [①] 基线"
if build_and_run; then ok 0 "基线：探针通过"; else ok 1 "基线：探针本来就不绿"; tail -20 "$TMP/b/out.txt" | sed 's/^/     /'; exit 1; fi

echo "▶ [②] 变异 A：书摘超长不截断"
python3 - <<'PY'
p='QiReaderLite/Core/QuoteCard.swift'
s=open(p).read()
s=s.replace('guard s.count > cap else { return s }','return s // mutated: 不截断')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 A 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 A 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [③] 变异 B：空白不压成单空格"
python3 - <<'PY'
p='QiReaderLite/Core/QuoteCard.swift'
s=open(p).read()
s=s.replace('if !lastWasSpace {','if true { // mutated: 不压空白')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 B 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 B 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [④] 变异 C：空书名不兜底「未命名」"
python3 - <<'PY'
p='QiReaderLite/Core/QuoteCard.swift'
s=open(p).read()
s=s.replace('(b.isEmpty ? "未命名" : b)','b // mutated: 不兜底未命名')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 C 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 C 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑤] 变异 D：目标值不过夹取（0 也能当目标）"
python3 - <<'PY'
p='QiReaderLite/Core/ReadingReport.swift'
s=open(p).read()
s=s.replace('let g = self.goalMinutes(goalMinutes)','let g = goalMinutes // mutated: 不夹取')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 D 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 D 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑥] 变异 E：最长连续不判「相邻」"
python3 - <<'PY'
p='QiReaderLite/Core/ReadingReport.swift'
s=open(p).read()
s=s.replace('if let p = prev, let diff = calendar.dateComponents([.day], from: p, to: d).day, diff == 1 {','if prev != nil { // mutated: 不判相邻')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 E 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 E 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑦] 变异 F：最爱月份取成最少那个"
python3 - <<'PY'
p='QiReaderLite/Core/ReadingReport.swift'
s=open(p).read()
s=s.replace('if let top = monthTotals.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }) {','if let top = monthTotals.min(by: { $0.value < $1.value }) { // mutated')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 F 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 F 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑧] 复原后必须恢复绿"
if build_and_run; then ok 0 "复原后探针恢复绿"; else ok 1 "复原后探针仍红"; fi

echo
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
