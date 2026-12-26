#!/usr/bin/env bash
# ============================================================
# 变异测试：离线镜像快照 + 封面取色
#
#   ① 镜像不过滤空正文        ② 镜像不校验格式头
#   ③ 对齐不看标题只吃 index   ④ 取色不过滤黑白
#   ⑤ 取色不把饱和度提到 0.35  ⑥ 取色不压亮度（白字读不清）
#   ⑦ hex 解析乱写也不 nil
#
# 每一种改坏都必须让探针变红 ⇒ 否则那条断言是摆设
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

TMP="$(mktemp -d)"
SRC1="QiReaderLite/Core/OfflineMirror.swift"
SRC2="QiReaderLite/Core/CoverTone.swift"
cp "$SRC1" "$TMP/om.bak"
cp "$SRC2" "$TMP/ct.bak"
restore() { cp "$TMP/om.bak" "$SRC1"; cp "$TMP/ct.bak" "$SRC2"; }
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
  cp test/mirror-tone-test.swift "$TMP/b/main.swift"
  if ! "$SWIFTC" -O "$TMP/b/main.swift" QiReaderLite/Core/OfflineMirror.swift QiReaderLite/Core/CoverTone.swift -o "$TMP/b/t" > "$TMP/b/err.txt" 2>&1; then
    echo "     （编译失败）"; sed -n 1,6p "$TMP/b/err.txt" | sed 's/^/     /'; return 2
  fi
  "$TMP/b/t" > "$TMP/b/out.txt" 2>&1
  return $?
}

echo "=== 变异测试：离线镜像快照 + 封面取色 ==="
echo "▶ [①] 基线"
if build_and_run; then ok 0 "基线：探针通过"; else ok 1 "基线：探针本来就不绿"; tail -20 "$TMP/b/out.txt" | sed 's/^/     /'; exit 1; fi

echo "▶ [②] 变异 A：镜像不过滤空正文"
python3 - <<'PY'
p='QiReaderLite/Core/OfflineMirror.swift'
s=open(p).read()
s=s.replace('.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }','.filter { _ in true } // mutated')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 A 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 A 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [③] 变异 B：镜像不校验格式头"
python3 - <<'PY'
p='QiReaderLite/Core/OfflineMirror.swift'
s=open(p).read()
s=s.replace('guard m.format == formatName, m.version == currentVersion else { return nil }','guard m.version == currentVersion else { return nil } // mutated: 不校验格式头')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 B 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 B 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [④] 变异 C：对齐只吃 index 不看标题"
python3 - <<'PY'
p='QiReaderLite/Core/OfflineMirror.swift'
s=open(p).read()
s=s.replace('if let t = titleByIdx[m.index], t == m.title {','if titleByIdx[m.index] != nil { // mutated: 不看标题')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 C 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 C 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑤] 变异 D：取色不过滤黑白"
python3 - <<'PY'
p='QiReaderLite/Core/CoverTone.swift'
s=open(p).read()
s=s.replace('if mx < 0.12 || mn > 0.92 { continue }','// mutated: 不过滤黑白')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 D 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 D 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑥] 变异 E：取色不把饱和度提到 0.35"
python3 - <<'PY'
p='QiReaderLite/Core/CoverTone.swift'
s=open(p).read()
s=s.replace('let ns = max(0.35, min(1.0, s))','let ns = s // mutated: 不保底饱和度')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 E 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 E 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑦] 变异 F：取色不压亮度（白字读不清）"
python3 - <<'PY'
p='QiReaderLite/Core/CoverTone.swift'
s=open(p).read()
s=s.replace('if lum > 0.5 {','if false { // mutated: 不压亮度')
open(p,'w').write(s)
PY
if build_and_run; then ok 1 "变异 F 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 F 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑧] 变异 G：hex 解析乱写也不 nil"
python3 - <<'PY'
p='QiReaderLite/Core/CoverTone.swift'
s=open(p).read()
s=s.replace('guard s.count == 6, let n = Int(s, radix: 16) else { return nil }','let n = Int(s, radix: 16) ?? 0 // mutated: 乱写当 0')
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
