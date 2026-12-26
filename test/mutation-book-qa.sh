#!/usr/bin/env bash
# ============================================================
# 变异测试：AI 整本问答 + 章节摘要存档
#
#   ① 关键词不做停用字过滤      ② 片段不按命中分排序（改按章号）
#   ③ 片段不按预算截断          ④ 多轮裁剪不保证 user 开头
#   ⑤ 摘要同章不覆盖（越存越多） ⑥ 时间线不对齐目录顺序
#
# 每一种改坏都必须让探针变红 ⇒ 否则那条断言是摆设
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

TMP="$(mktemp -d)"
SRC1="QiReaderLite/Core/BookQA.swift"
SRC2="QiReaderLite/Core/ChapterSummaryStore.swift"
cp "$SRC1" "$TMP/qa.bak"
cp "$SRC2" "$TMP/css.bak"
restore() { cp "$TMP/qa.bak" "$SRC1"; cp "$TMP/css.bak" "$SRC2"; }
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
  cp test/book-qa-test.swift "$TMP/b/main.swift"
  if ! "$SWIFTC" -O "$TMP/b/main.swift" QiReaderLite/Core/BookQA.swift QiReaderLite/Core/ChapterSummaryStore.swift -o "$TMP/b/t" > "$TMP/b/err.txt" 2>&1; then
    echo "     （编译失败）"; sed -n 1,6p "$TMP/b/err.txt" | sed 's/^/     /'; return 2
  fi
  "$TMP/b/t" > "$TMP/b/out.txt" 2>&1
  return $?
}

echo "=== 变异测试：AI 整本问答 + 章节摘要存档 ==="
echo "▶ [①] 基线"
if build_and_run; then ok 0 "基线：探针通过"; else ok 1 "基线：探针本来就不绿"; tail -20 "$TMP/b/out.txt" | sed 's/^/     /'; exit 1; fi

echo "▶ [②] 变异 A：关键词不做停用字过滤"
python3 - <<'PY'
p='QiReaderLite/Core/BookQA.swift'
s=open(p).read()
s=s.replace('if stopChars.contains(a) || stopChars.contains(b) { continue }','// mutated: 停用字不过滤')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 A 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 A 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [③] 变异 B：片段不按命中分排序（改按章号）"
python3 - <<'PY'
p='QiReaderLite/Core/BookQA.swift'
s=open(p).read()
s=s.replace('scored.sort { $0.score != $1.score ? $0.score > $1.score : $0.index < $1.index }','scored.sort { $0.index < $1.index } // mutated: 不按命中分排')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 B 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 B 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [④] 变异 C：片段不按预算截断"
python3 - <<'PY'
p='QiReaderLite/Core/BookQA.swift'
s=open(p).read()
s=s.replace('if block.count > room {','if false { // mutated: 不按预算截断')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 C 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 C 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑤] 变异 D：多轮不裁剪（历史无限长）"
python3 - <<'PY'
p='QiReaderLite/Core/BookQA.swift'
s=open(p).read()
s=s.replace('var tail = Array(out.suffix(maxHistory - 1))','var tail = Array(out) // mutated: 不裁剪')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 D 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 D 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑥] 变异 E：摘要同章不覆盖"
python3 - <<'PY'
p='QiReaderLite/Core/ChapterSummaryStore.swift'
s=open(p).read()
s=s.replace('list.removeAll { $0.chapterTitle == t }','// mutated: 同章不覆盖')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 E 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 E 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑦] 变异 F：时间线不对齐目录顺序"
python3 - <<'PY'
p='QiReaderLite/Core/ChapterSummaryStore.swift'
s=open(p).read()
s=s.replace('known.sort { $0.0 < $1.0 }','// mutated: 不对齐目录顺序')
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
