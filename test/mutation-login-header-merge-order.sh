#!/usr/bin/env bash
# ============================================================
# ===== 变异测试：登录头槽的「形态 + 合并优先级」门禁必须抓得住「改回去」 =====
#
# 跑法：bash test/mutation-login-header-merge-order.sh
#
# 四个变异 = 四种「把这次修复改回去」：
#   ① 引擎把登录头槽挪回【最后】合（= 旧值盖掉源方新 token ⇒ 403 的老坑）
#   ② 引擎把【裸凭据】也注入成请求头（没有头名 ⇒ 凭据发到错域名）
#   ③ 宿主探针退回自己解析（探针发的头 ≠ 真机请求的头 ⇒ 假「已登录」）
#   ④ 宿主诊断退回【不分形态】（对 JSON 头表误报「不是合法 base64」）
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

GATE="test/login-header-merge-order.test.js"
SWIFT_GATE="test/login-header-shape-test.swift"
RS="LegadoEngine/Sources/ChaiyueEngine/Engine/RuleSession.swift"
ESH="LegadoEngine/Sources/ChaiyueEngine/Support/LoginHeaderShape.swift"
LS="QiReaderLite/Core/LoginStatus.swift"
FP="QiReaderLite/Core/TokenFingerprint.swift"

TMP="$(mktemp -d)"
cp "$RS" "$TMP/rs.bak"
cp "$ESH" "$TMP/esh.bak"
cp "$LS" "$TMP/ls.bak"
cp "$FP" "$TMP/fp.bak"
# ⚠️ 备份列表必须覆盖【每一个会被变异改到的文件】（漏一个 ⇒ 变异留在源码里）
restore() { cp "$TMP/rs.bak" "$RS"; cp "$TMP/esh.bak" "$ESH"; cp "$TMP/ls.bak" "$LS"; cp "$TMP/fp.bak" "$FP"; }
trap 'restore; rm -rf "$TMP"' EXIT

pass=0; fail=0
ok() { if [ "$1" = "0" ]; then pass=$((pass+1)); echo "  ✓ $2"; else fail=$((fail+1)); echo "  ✗ $2"; fi; }

# ── swiftc（Swift 门禁要真编真跑）──────────────────────────────
SWIFTC=""
for c in /tmp/swift/usr/bin/swiftc \
         "$(dirname "$(dirname "$0")")/../.toolchain/swift/usr/bin/swiftc" \
         "$(command -v swiftc || true)"; do
  [ -x "$c" ] && { SWIFTC="$c"; break; }
done
if [ -n "$SWIFTC" ] && [ ! -x /tmp/swift/usr/bin/swiftc ]; then
  WLIB="$(cd "$(dirname "$(dirname "$SWIFTC")")" && pwd)"
  [ -d "$WLIB" ] && { mkdir -p /tmp 2>/dev/null; ln -sfn "$WLIB" /tmp/swift 2>/dev/null || true; }
fi
if [ -d /tmp/swift/usr/lib/swift/linux ]; then
  export LD_LIBRARY_PATH="/tmp/swift/usr/lib/swift/linux:${LD_LIBRARY_PATH:-}"
fi

run_swift_gate() {  # $1=输出文件
  if [ -z "$SWIFTC" ]; then echo "  ⚠ 没找到 swiftc ⇒ Swift 门禁跳过（别当绿）"; return 2; fi
  mkdir -p "$TMP/shape"
  cp "$SWIFT_GATE" "$TMP/shape/main.swift"
  "$SWIFTC" -O "$TMP/shape/main.swift" \
    LegadoEngine/Sources/ChaiyueEngine/Support/LoginHeaderShape.swift \
    LegadoEngine/Sources/ChaiyueEngine/Support/LenientJSON.swift \
    LegadoEngine/Sources/ChaiyueEngine/Support/Strings.swift \
    -o "$TMP/shape-bin" 2>"$TMP/swift_err.txt" || { echo "  ❌ Swift 门禁编译失败："; head -20 "$TMP/swift_err.txt"; return 2; }
  "$TMP/shape-bin" > "$1" 2>&1
}

run_mutation() {  # $1=名字 $2=说明 $3=python 脚本文件 $4=要跑的门禁(node=1 / swift=2)
  python3 "$3" || { ok 1 "$1：变异脚本自己跑挂了（代码与脚本不同步）"; restore; return; }
  local out="$TMP/out_$4.txt"
  if [ "$4" = "1" ]; then
    node "$GATE" > "$out" 2>&1
  else
    run_swift_gate "$out"
  fi
  if [ $? -eq 0 ]; then
    ok 1 "**$1 后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
  elif [ $? -eq 2 ]; then
    ok 1 "$1：门禁跑不起来（跳过）"
  else
    ok 0 "$1 后门禁红了 ⇒ $2 被钉住"
    grep -E "✗" "$out" | head -3 | sed 's/^/     /'
  fi
  restore
}

echo "=== 变异测试：登录头槽的形态 + 合并优先级 ==="

echo "▶ [①] 基线（未变异）"
if node "$GATE" > "$TMP/base.txt" 2>&1; then ok 0 "基线：node 门禁通过"; else ok 1 "基线：node 门禁就红 ⇒ 门禁写错了"; tail -20 "$TMP/base.txt" | sed 's/^/     /'; fi
run_swift_gate "$TMP/base_swift.txt"
case $? in 0) ok 0 "基线：Swift 形态门禁通过";; 2) ok 1 "基线：Swift 门禁跑不起来";; *) ok 1 "基线：Swift 门禁就红 ⇒ 门禁写错了"; tail -20 "$TMP/base_swift.txt" | sed 's/^/     /';; esac

# ── 变异 A：引擎把登录头槽挪回【最后】合 ─────────────────────────
cat > "$TMP/mA.py" <<'PY'
import pathlib
p = pathlib.Path("LegadoEngine/Sources/ChaiyueEngine/Engine/RuleSession.swift")
s = p.read_text(encoding="utf-8")
lines = s.split(chr(10))
i_slot = next(i for i, l in enumerate(lines) if "① 登录头槽" in l)
i_src  = next(i for i, l in enumerate(lines) if "② 源级 header" in l)
i_ua   = next(i for i, l in enumerate(lines) if "③ UA 缺省" in l)
assert i_slot < i_src < i_ua, "找不到三段合并块"
slot = lines[i_slot:i_src]
src  = lines[i_src:i_ua]
lines[i_slot:i_ua] = src + slot
p.write_text(chr(10).join(lines), encoding="utf-8")
print("     （把登录头槽挪回最后合 ⇒ 旧值盖掉源方新 token）")
PY
echo "▶ [②] 变异 A：登录头槽挪回【最后】合"
run_mutation "变异 A" "「源级 header 压过登录头槽」" "$TMP/mA.py" 1

# ── 变异 B：裸凭据也被注入成请求头 ───────────────────────────────
cat > "$TMP/mB.py" <<'PY'
import pathlib
p = pathlib.Path("LegadoEngine/Sources/ChaiyueEngine/Support/LoginHeaderShape.swift")
s = p.read_text(encoding="utf-8")
old = "            return [:]"
assert old in s, "没找到裸凭据分支"
s = s.replace(old, "            return [\"authorization\": text]", 1)
p.write_text(s, encoding="utf-8")
print("     （裸凭据也注入成 authorization 头 ⇒ 凭据发到错域名）")
PY
echo "▶ [③] 变异 B：裸凭据也注入成请求头"
run_mutation "变异 B" "「裸凭据不注入」" "$TMP/mB.py" 2

# ── 变异 C：宿主探针退回自己解析 ─────────────────────────────────
cat > "$TMP/mC.py" <<'PY'
import pathlib
p = pathlib.Path("QiReaderLite/Core/LoginStatus.swift")
s = p.read_text(encoding="utf-8")
old = "LoginHeaderShape.headerMap(lh)"
assert old in s, "没找到探针的注入规则"
s = s.replace(old, "LegadoCompat.parseLoginHeader(lh)", 1)
p.write_text(s, encoding="utf-8")
print("     （探针退回自己解析 ⇒ 探针发的头 ≠ 真机请求的头）")
PY
echo "▶ [④] 变异 C：宿主探针退回自己解析"
run_mutation "变异 C" "「探针与引擎同规则」" "$TMP/mC.py" 1

# ── 变异 D：宿主诊断退回不分形态 ─────────────────────────────────
cat > "$TMP/mD.py" <<'PY'
import pathlib
p = pathlib.Path("QiReaderLite/Core/TokenFingerprint.swift")
s = p.read_text(encoding="utf-8")
old = "LoginHeaderShape.classify(raw)"
assert old in s, "没找到形态判定"
s = s.replace(old, '"".self', 1)
p.write_text(s, encoding="utf-8")
print("     （诊断退回复制形态判定 ⇒ 对 JSON 头表误报「不是合法 base64」）")
PY
echo "▶ [⑤] 变异 D：宿主诊断退回【不分形态】"
run_mutation "变异 D" "「诊断必须分形态」" "$TMP/mD.py" 1

echo "▶ [⑥] 复原后必须恢复绿"
restore
if node "$GATE" > "$TMP/after.txt" 2>&1; then ok 0 "复原后 node 门禁恢复绿"; else ok 1 "复原后 node 门禁仍红 ⇒ 变异没复原干净"; tail -20 "$TMP/after.txt" | sed 's/^/     /'; fi
run_swift_gate "$TMP/after_swift.txt"
case $? in 0) ok 0 "复原后 Swift 形态门禁恢复绿";; *) ok 1 "复原后 Swift 门禁仍红 ⇒ 变异没复原干净";; esac

echo
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
