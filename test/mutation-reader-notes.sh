#!/usr/bin/env bash
# ============================================================
# 变异测试：批注本（ReaderNotesStore）
#
#   ① 排序反过来            ② 删不掉
#   ③ 改想法不生效          ④ 导出丢了「想法」行
#   ⑤ 清空后留着空键        ⑥ 空摘录也输出（留空标题）
#
# 每一种改坏都必须让探针变红 ⇒ 否则那条断言是摆设
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

TMP="$(mktemp -d)"
SRC="QiReaderLite/Core/ReaderNotes.swift"
cp "$SRC" "$TMP/rn.bak"
restore() { cp "$TMP/rn.bak" "$SRC"; }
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
  cp test/reader-notes-test.swift "$TMP/b/main.swift"
  if ! "$SWIFTC" -O "$TMP/b/main.swift" QiReaderLite/Core/ReaderNotes.swift -o "$TMP/b/t" > "$TMP/b/err.txt" 2>&1; then
    echo "     （编译失败）"; sed -n 1,6p "$TMP/b/err.txt" | sed 's/^/     /'; return 2
  fi
  "$TMP/b/t" > "$TMP/b/out.txt" 2>&1
  return $?
}

echo "=== 变异测试：批注本 ==="
echo "▶ [①] 基线"
if build_and_run; then ok 0 "基线：探针通过"; else ok 1 "基线：探针本来就不绿"; tail -20 "$TMP/b/out.txt" | sed 's/^/     /'; exit 1; fi

echo "▶ [②] 变异 A：排序反过来"
python3 - <<'PY'
p='QiReaderLite/Core/ReaderNotes.swift'
s=open(p).read()
s=s.replace('a.chapter != b.chapter ? a.chapter < b.chapter : a.offset < b.offset','a.chapter != b.chapter ? a.chapter > b.chapter : a.offset > b.offset // mutated: 倒序')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 A 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 A 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [③] 变异 B：删不掉"
python3 - <<'PY'
p='QiReaderLite/Core/ReaderNotes.swift'
s=open(p).read()
s=s.replace('all[bookUrl]?.removeAll { $0.id == id }','// mutated: 删不掉')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 B 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 B 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [④] 变异 C：改想法不生效"
python3 - <<'PY'
p='QiReaderLite/Core/ReaderNotes.swift'
s=open(p).read()
s=s.replace('all[bookUrl]?[i].note = note','// mutated: 不写回想法')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 C 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 C 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑤] 变异 D：导出丢了「想法」行"
python3 - <<'PY'
p='QiReaderLite/Core/ReaderNotes.swift'
s=open(p).read()
s=s.replace('out += "\\n想法：" + note.replacingOccurrences(of: "\\n", with: " ")','// mutated: 不导想法')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 D 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 D 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑥] 变异 E：清空后留着空键"
python3 - <<'PY'
p='QiReaderLite/Core/ReaderNotes.swift'
s=open(p).read()
s=s.replace('if all[bookUrl]?.isEmpty == true { all.removeValue(forKey: bookUrl) }','if all[bookUrl]?.isEmpty == true && false { all.removeValue(forKey: bookUrl) } // mutated: 留空键')
s=s.replace('all.removeValue(forKey: bookUrl)\n        persist(all)','all[bookUrl] = [] // mutated: 清空留空数组\n        persist(all)')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 E 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 E 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑦] 变异 F：空摘录也输出"
python3 - <<'PY'
p='QiReaderLite/Core/ReaderNotes.swift'
s=open(p).read()
s=s.replace('guard !excerpt.isEmpty else { continue }','// mutated: 空摘录也出')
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
