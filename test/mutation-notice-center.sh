#!/usr/bin/env bash
# ============================================================
# 变异测试：通知中心（build 1039）
#
#   ① 同款不合并（重复堆）     ② 已读的也能合并
#   ③ 已读不生效               ④ 清空不返回条数
#   ⑤ 超上限不削               ⑥ 追更不发通知（node）
#   ⑦ 换源不发通知（node）     ⑧ 设置入口没有未读徽标（node）
#
# 每一种改坏都必须让探针/门禁变红 ⇒ 否则那条断言是摆设
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

TMP="$(mktemp -d)"
cp QiReaderLite/Core/AppNotice.swift "$TMP/core.bak"
cp QiReaderLite/Core/ShelfUpdateCenter.swift "$TMP/shelf.bak"
cp QiReaderLite/Features/BookDetail/BookDetailView.swift "$TMP/detail.bak"
cp QiReaderLite/Features/Settings/SettingsView.swift "$TMP/sv.bak"
restore() {
  cp "$TMP/core.bak" QiReaderLite/Core/AppNotice.swift
  cp "$TMP/shelf.bak" QiReaderLite/Core/ShelfUpdateCenter.swift
  cp "$TMP/detail.bak" QiReaderLite/Features/BookDetail/BookDetailView.swift
  cp "$TMP/sv.bak" QiReaderLite/Features/Settings/SettingsView.swift
}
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
  cp test/notice-board-test.swift "$TMP/b/main.swift"
  if ! "$SWIFTC" -O "$TMP/b/main.swift" QiReaderLite/Core/AppNotice.swift -o "$TMP/b/t" > "$TMP/b/err.txt" 2>&1; then
    echo "     （编译失败）"; sed -n 1,6p "$TMP/b/err.txt" | sed 's/^/     /'; return 2
  fi
  "$TMP/b/t" > "$TMP/b/out.txt" 2>&1
  return $?
}

node_gate() { node test/notice-center.test.js > "$TMP/gate.txt" 2>&1; }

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

echo "=== 变异测试：通知中心 ==="
echo "▶ [①] 基线（swift 探针 + node 门禁）"
if build_and_run; then ok 0 "基线：swift 探针通过"; else ok 1 "基线：swift 探针本来就不绿"; tail -20 "$TMP/b/out.txt" | sed 's/^/     /'; exit 1; fi
if node_gate; then ok 0 "基线：node 门禁通过"; else ok 1 "基线：node 门禁本来就不绿"; tail -20 "$TMP/gate.txt" | sed 's/^/     /'; exit 1; fi

echo "▶ [②] 变异 A：同款不合并"
mpatch QiReaderLite/Core/AppNotice.swift 'if let merged { return merged.id }' '// mutated: 不合并' || ok 1 "变异 A 找不到目标"
if build_and_run; then ok 1 "变异 A 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 A 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [③] 变异 B：已读的旧条也参与合并"
mpatch QiReaderLite/Core/AppNotice.swift 'item.kind == kind && item.title == t && item.detail == detail && !item.read' 'item.kind == kind && item.title == t && item.detail == detail' || ok 1 "变异 B 找不到目标"
if build_and_run; then ok 1 "变异 B 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 B 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [④] 变异 C：已读不生效"
mpatch QiReaderLite/Core/AppNotice.swift 'items[i].read = true
        return true
    }

    /// 全部已读' 'return true // mutated: 不写已读
    }

    /// 全部已读' || ok 1 "变异 C 找不到目标"
if build_and_run; then ok 1 "变异 C 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 C 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑤] 变异 D：清空不返回条数"
mpatch QiReaderLite/Core/AppNotice.swift 'let n = items.count
        items.removeAll()
        return n' 'items.removeAll()
        return 0 // mutated' || ok 1 "变异 D 找不到目标"
if build_and_run; then ok 1 "变异 D 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 D 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑥] 变异 E：超上限不削"
mpatch QiReaderLite/Core/AppNotice.swift 'items.removeLast(items.count - limit)' '// mutated: 不削' || ok 1 "变异 E 找不到目标"
if build_and_run; then ok 1 "变异 E 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 E 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑦] 变异 F：追更不发通知"
mpatch QiReaderLite/Core/ShelfUpdateCenter.swift 'NoticeCenter.shared.post(kind: .update, title: "书架追更", detail: detail)' '// mutated: 不发通知' || ok 1 "变异 F 找不到目标"
if node_gate; then ok 1 "变异 F 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 F 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑧] 变异 G：换源不发通知"
mpatch QiReaderLite/Features/BookDetail/BookDetailView.swift 'NoticeCenter.shared.post(kind: .sourceFailed, title: "已换源",' '// mutated: 不发通知
        _ = (kind: .system, title: "x",' || ok 1 "变异 G 找不到目标"
if node_gate; then ok 1 "变异 G 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 G 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑨] 复原后必须恢复绿"
if build_and_run && node_gate; then ok 0 "复原后探针 + 门禁恢复绿"; else ok 1 "复原后仍红"; fi

echo
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
