#!/usr/bin/env bash
# ============================================================
# 变异测试：P4 九项（build 1046）
#
#   swift 探针（test/p4-test.swift）+ node 结构门禁（test/p4.test.js）
#
#   ① 迁移不读章号              ② 分享码 filter 不筛白名单
#   ③ 分享码校验常量改一位       ④ 进度摘要章号错位
#   ⑤ 剪贴板不认分享码           ⑥ CRC32 多项式改一位
#   ⑦ 加密备份不验校验位         ⑧ 草稿 {{key}} 没还原
#   ⑨ 分享码面板不写设置       ⑩ 详情页不弹传进度面板
#   ⑪ 回前台不查剪贴板         ⑫ 录制不调草稿生成
#   ⑬ 扫码器又变 private
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

TMP="$(mktemp -d)"
SWIFT_FILES=(
  QiReaderLite/Core/MigrationImport.swift
  QiReaderLite/Core/ShareCode.swift
  QiReaderLite/Core/ProgressCode.swift
  QiReaderLite/Core/ClipboardDetect.swift
  QiReaderLite/Core/EPUBBuilder.swift
  QiReaderLite/Core/EncryptedBackup.swift
  QiReaderLite/Core/RecordedSourceGen.swift
  QiReaderLite/Core/HongguoCrypto.swift
)
OTHER_FILES=(
  QiReaderLite/Features/Settings/BackupExtrasCard.swift
  QiReaderLite/Features/BookDetail/BookDetailView.swift
  QiReaderLite/App/QiReaderLiteApp.swift
  QiReaderLite/Features/Sources/WebRecorderView.swift
  QiReaderLite/Features/Sources/SourceQRCode.swift
)
for f in "${SWIFT_FILES[@]}" "${OTHER_FILES[@]}"; do
  mkdir -p "$TMP/bak/$(dirname "$f")"
  cp "$f" "$TMP/bak/$f"
done
restore() {
  for f in "${SWIFT_FILES[@]}" "${OTHER_FILES[@]}"; do
    cp "$TMP/bak/$f" "$f"
  done
}
trap 'restore; rm -rf "$TMP"' EXIT

SWIFTC=""
for c in /workspace/.toolchain/swift-6.3-RELEASE-ubuntu22.04/usr/bin/swiftc /workspace/.toolchain/swift/usr/bin/swiftc "$(command -v swiftc || true)"; do
  [ -x "$c" ] && SWIFTC="$c" && break
done
if [ -z "$SWIFTC" ]; then echo "⚠️ 没找到 swiftc ⇒ 跳过"; exit 0; fi
# ⭐ lib 必须跟编译器同版本（build 1045 实证：混版本会让底层探针 segfault）
SWIFT_LIB_DIR="$(cd "$(dirname "$SWIFTC")/.." && pwd)/lib/swift/linux"
export LD_LIBRARY_PATH="$SWIFT_LIB_DIR:${LD_LIBRARY_PATH:-}"

pass=0; fail=0
ok() { if [ "$1" = "0" ]; then pass=$((pass+1)); echo "  ✓ $2"; else fail=$((fail+1)); echo "  ✗ $2"; fi; }

build_and_run() {
  mkdir -p "$TMP/b"
  cp test/p4-test.swift "$TMP/b/main.swift"
  if ! "$SWIFTC" -O "$TMP/b/main.swift" "${SWIFT_FILES[@]}" -o "$TMP/b/t" > "$TMP/b/err.txt" 2>&1; then
    echo "     （编译失败）"; sed -n 1,6p "$TMP/b/err.txt" | sed 's/^/     /'; return 2
  fi
  "$TMP/b/t" > "$TMP/b/out.txt" 2>&1
  return $?
}

node_gate() { node test/p4.test.js > "$TMP/gate.txt" 2>&1; }

mpatch() {
  python3 - "$1" "$2" "$3" <<'AAAA'
import sys
p, old, new = sys.argv[1], sys.argv[2], sys.argv[3]
s = open(p, encoding='utf-8').read()
if old not in s:
    print('MUTATION_TARGET_MISSING', file=sys.stderr)
    sys.exit(3)
open(p, 'w', encoding='utf-8').write(s.replace(old, new, 1))
AAAA
}

echo "=== 变异测试：P4 九项 ==="
echo "▶ [①] 基线（swift 探针 + node 门禁）"
if build_and_run; then ok 0 "基线：swift 探针通过"; else ok 1 "基线：swift 探针本来就不绿"; tail -20 "$TMP/b/out.txt" | sed 's/^/     /'; exit 1; fi
if node_gate; then ok 0 "基线：node 门禁通过"; else ok 1 "基线：node 门禁本来就不绿"; tail -20 "$TMP/gate.txt" | sed 's/^/     /'; exit 1; fi

echo "▶ [②] 变异 A：迁移不读章号"
mpatch QiReaderLite/Core/MigrationImport.swift 'for key in ["durChapterIndex", "chapterIndex", "lastChapterIndex"] {' 'for key in ["chapterIndex"] {' || ok 1 "变异 A 找不到目标"
if build_and_run; then ok 1 "变异 A 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 A 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [③] 变异 B：分享码 filter 不筛白名单"
mpatch QiReaderLite/Core/ShareCode.swift 'for (k, v) in settings where allowedKeys.contains(k) { out[k] = v }' 'for (k, v) in settings { out[k] = v }' || ok 1 "变异 B 找不到目标"
if build_and_run; then ok 1 "变异 B 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 B 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [④] 变异 C：分享码校验常量改一位"
mpatch QiReaderLite/Core/ShareCode.swift 'var h: UInt32 = 0x811C_9DC5' 'var h: UInt32 = 0x811C_9DC6' || ok 1 "变异 C 找不到目标"
if build_and_run; then ok 1 "变异 C 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 C 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑤] 变异 D：进度摘要章号错位"
mpatch QiReaderLite/Core/ProgressCode.swift 's += " · 第 \(p.chapterIndex + 1) 章"' 's += " · 第 \(p.chapterIndex) 章"' || ok 1 "变异 D 找不到目标"
if build_and_run; then ok 1 "变异 D 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 D 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑥] 变异 E：剪贴板不认分享码"
mpatch QiReaderLite/Core/ClipboardDetect.swift 'if t.hasPrefix(ShareCode.prefix) { return .shareCode }' 'if t.hasPrefix(ShareCode.prefix) { return .none }' || ok 1 "变异 E 找不到目标"
if build_and_run; then ok 1 "变异 E 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 E 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑦] 变异 F：CRC32 多项式改一位"
mpatch QiReaderLite/Core/EPUBBuilder.swift '0xEDB8_8320' '0xEDB8_8321' || ok 1 "变异 F 找不到目标"
if build_and_run; then ok 1 "变异 F 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 F 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑧] 变异 G：加密备份不验校验位"
mpatch QiReaderLite/Core/EncryptedBackup.swift 'guard Array(framed.prefix(8)) == checksum8(plain) else { return nil }' '// mutated: 不验校验' || ok 1 "变异 G 找不到目标"
if build_and_run; then ok 1 "变异 G 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 G 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑨] 变异 H：草稿 {{key}} 没还原"
mpatch QiReaderLite/Core/RecordedSourceGen.swift '.replacingOccurrences(of: "%7B%7Bkey%7D%7D", with: "{{key}}")' '.replacingOccurrences(of: "%7B%7Bkey%7D%7D", with: "%7B%7Bkey%7D%7D")' || ok 1 "变异 H 找不到目标"
if build_and_run; then ok 1 "变异 H 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 H 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑩] 变异 I：分享码面板不写设置"
mpatch QiReaderLite/Features/Settings/BackupExtrasCard.swift 'let n = ShareCodeSupport.apply(dict)' 'let n = 0' || ok 1 "变异 I 找不到目标"
if node_gate; then ok 1 "变异 I 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 I 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑪] 变异 J：详情页不弹传进度面板"
mpatch QiReaderLite/Features/BookDetail/BookDetailView.swift 'ProgressQRSheet(book: book, chapterIndex: progressChapterIndex, chapterTitle: progressChapterTitle)' 'EmptyView()' || ok 1 "变异 J 找不到目标"
if node_gate; then ok 1 "变异 J 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 J 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑫] 变异 K：回前台不查剪贴板"
mpatch QiReaderLite/App/QiReaderLiteApp.swift 'if phase == .active { checkClipboard() }' '// mutated' || ok 1 "变异 K 找不到目标"
if node_gate; then ok 1 "变异 K 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 K 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑬] 变异 L：录制不调草稿生成"
mpatch QiReaderLite/Features/Sources/WebRecorderView.swift 'RecordedSourceGen.draft(siteURL: site, requests: reqs)' 'SourceDraft(json: "{}", notes: [], confidence: 0)' || ok 1 "变异 L 找不到目标"
if node_gate; then ok 1 "变异 L 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 L 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑭] 变异 M：扫码器又变 private"
mpatch QiReaderLite/Features/Sources/SourceQRCode.swift 'struct QRScannerRepresentable: UIViewControllerRepresentable {' 'private struct QRScannerRepresentable: UIViewControllerRepresentable {' || ok 1 "变异 M 找不到目标"
if node_gate; then ok 1 "变异 M 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 M 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑮] 复原后必须恢复绿"
if build_and_run && node_gate; then ok 0 "复原后探针 + 门禁恢复绿"; else ok 1 "复原后仍红"; fi

echo
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
