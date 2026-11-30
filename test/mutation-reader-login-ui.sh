#!/usr/bin/env bash
# ============================================================
# ⭐⭐⭐⭐⭐ **变异测试：登录界面门禁必须抓得住「把修复改回去」**（2026-12-01）⭐⭐⭐⭐⭐
#
# 跑法：bash test/mutation-reader-login-ui.sh
#
# ⭐⭐⭐⭐⭐ **每个变异都对应一种「把修复改回去」的方式**：
#   ① 宿主把 `NavigationStack` 那层壳加回来     ⇒ 又变成「两个标题 + 底部条不吸底」
#   ② 把「重置引擎」从按钮插槽里删掉           ⇒ **能力丢失**（用户最在意的那条）
#   ③ 把包里的 `extraCards` 默认值改成非 nil   ⇒ **污染柴阅原版**（原版不该有额外卡片）
#   ④ 桥接层不���传 `extraCards`                 ⇒ 插槽形同虚设
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

GATE="test/reader-login-ui.test.js"
HOST="QiReaderLite/Features/Sources/SourceLoginSheet.swift"
FORM="LegadoEngine/Sources/ChaiyueReader/ChaiyueLoginForm.swift"
BRIDGE="LegadoEngine/Sources/LegadoEngine/ChaiyueLoginFormBridge.swift"

TMP="$(mktemp -d)"
for f in "$HOST" "$FORM" "$BRIDGE"; do cp "$f" "$TMP/$(basename "$f").bak"; done
restore() {
  for f in "$HOST" "$FORM" "$BRIDGE"; do cp "$TMP/$(basename "$f").bak" "$f"; done
}
trap 'restore; rm -rf "$TMP"' EXIT

pass=0; fail=0
ok() { if [ "$1" = "0" ]; then pass=$((pass+1)); echo "  ✓ $2"; else fail=$((fail+1)); echo "  ✗ $2"; fi; }

echo "=== 变异测试：登录界面门禁必须抓得住「把修复改回去」 ==="

echo "▶ [①] 基线（未变异）"
if node "$GATE" > "$TMP/base.txt" 2>&1; then
  ok 0 "基线：门禁通过"
else
  ok 1 "基线：门禁本来就不绿（先修好再来做变异）"
  tail -30 "$TMP/base.txt" | sed 's/^/     /'
  echo "通过 $pass / 失败 $fail"; exit 1
fi

echo "▶ [②] 变异 A：宿主把 NavigationStack 那层壳加回来"
python3 - <<'PY'
p = "QiReaderLite/Features/Sources/SourceLoginSheet.swift"
s = open(p, encoding="utf-8").read()
old = """            ChaiyueLoginFormBridge(rows: loginRows,"""
new = """            NavigationStack {
            ChaiyueLoginFormBridge(rows: loginRows,"""
assert old in s, "没找到表单调用（变异脚本与代码不同步）"
s = s.replace(old, new, 1)
old2 = """                    variableText = SourceVariables.variable(for: source.bookSourceUrl)
                }
        }
    }"""
new2 = """                    variableText = SourceVariables.variable(for: source.bookSourceUrl)
                }
            }
            .navigationTitle("登录")
        }
    }"""
assert old2 in s
s = s.replace(old2, new2, 1)
open(p, "w", encoding="utf-8").write(s)
print("     （NavigationStack 壳已加回来）")
PY
if node "$GATE" > "$TMP/mutA.txt" 2>&1; then
  ok 1 "⭐⭐⭐ **变异后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
else
  ok 0 "⭐ 变异后门禁红了 ⇒ 「整页必须是柴阅的」被钉住"
  grep -E "✗" "$TMP/mutA.txt" | head -3 | sed 's/^/     /'
fi
restore

echo "▶ [③] 变异 B：把「重置引擎」从按钮插槽里删掉（能力丢失）"
python3 - <<'PY'
p = "QiReaderLite/Features/Sources/SourceLoginSheet.swift"
s = open(p, encoding="utf-8").read()
old = """        items.append(ChaiyueLoginAction(title: "重置引擎", icon: "arrow.clockwise") {
            self.resetEngine()
        })
"""
assert old in s, "没找到「重置引擎」按钮（变异脚本与代码不同步）"
open(p, "w", encoding="utf-8").write(s.replace(old, "", 1))
print("     （「重置引擎」被删了）")
PY
if node "$GATE" > "$TMP/mutB.txt" 2>&1; then
  ok 1 "⭐⭐⭐ **变异后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
else
  ok 0 "⭐ 变异后门禁红了 ⇒ 「轻阅的能力一个都不许丢」被钉住"
  grep -E "✗" "$TMP/mutB.txt" | head -3 | sed 's/^/     /'
fi
restore

echo "▶ [④] 变异 C：把包里的 extraCards 默认值改成非 nil（污染柴阅原版）"
python3 - <<'PY'
p = "LegadoEngine/Sources/ChaiyueReader/ChaiyueLoginForm.swift"
s = open(p, encoding="utf-8").read()
old = "    public var extraCards: AnyView? = nil"
new = "    public var extraCards: AnyView? = AnyView(Text(\"x\"))"
assert old in s, "没找到 extraCards 默认值（变异脚本与代码不同步）"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （extraCards 默认值已改成非 nil）")
PY
if node "$GATE" > "$TMP/mutC.txt" 2>&1; then
  ok 1 "⭐⭐⭐ **变异后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
else
  ok 0 "⭐ 变异后门禁红了 ⇒ 「插槽默认空 ⇒ 柴阅原版不变」被钉住"
  grep -E "✗" "$TMP/mutC.txt" | head -3 | sed 's/^/     /'
fi
restore

echo "▶ [⑤] 变异 D：桥接层不透传 extraCards（插槽形同虚设）"
python3 - <<'PY'
p = "LegadoEngine/Sources/LegadoEngine/ChaiyueLoginFormBridge.swift"
s = open(p, encoding="utf-8").read()
old = "                         extraCards: extraCards,"
new = "                         extraCards: nil,"
assert old in s, "没找到桥接层的透传（变异脚本与代码不同步）"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （桥接层不透传 extraCards 了）")
PY
if node "$GATE" > "$TMP/mutD.txt" 2>&1; then
  ok 1 "⭐⭐⭐ **变异后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
else
  ok 0 "⭐ 变异后门禁红了 ⇒ 「桥接层必须透传插槽」被钉住"
  grep -E "✗" "$TMP/mutD.txt" | head -3 | sed 's/^/     /'
fi
restore

echo "▶ [⑥] 变异 E：把包里的 init 里的 extraCards 参数删掉（★ CI640 实锤过的错）"
python3 - <<'PY'
p = "LegadoEngine/Sources/ChaiyueReader/ChaiyueLoginForm.swift"
s = open(p, encoding="utf-8").read()
old = "                extraCards: AnyView? = nil,\n"
assert old in s, "没找到 init 里的 extraCards 参数（变异脚本与代码不同步）"
open(p, "w", encoding="utf-8").write(s.replace(old, "", 1))
print("     （init 里的 extraCards 参数已删）")
PY
if node "$GATE" > "$TMP/mutE.txt" 2>&1; then
  ok 1 "⭐⭐⭐ **变异后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
else
  ok 0 "⭐ 变异后门禁红了 ⇒ 「插槽必须写进 init」被钉住（这类错 CI640 才抓到过）"
  grep -E "✗" "$TMP/mutE.txt" | head -3 | sed 's/^/     /'
fi
restore

echo "▶ [⑦] 复原后必须恢复绿"
restore
if node "$GATE" > "$TMP/after.txt" 2>&1; then
  ok 0 "复原后门禁恢复绿"
else
  ok 1 "复原后门禁仍红 ⇒ 变异没复原干净"
  tail -30 "$TMP/after.txt" | sed 's/^/     /'
fi

echo
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
