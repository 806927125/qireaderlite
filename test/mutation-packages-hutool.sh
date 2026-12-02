#!/usr/bin/env bash
# ============================================================
# ⭐⭐⭐⭐⭐ **变异测试：Hutool 垫层门禁必须抓得住「把垫层改回去」**（2026-12-03）⭐⭐⭐⭐⭐
#
# 跑法：bash test/mutation-packages-hutool.sh
#
# ⭐⭐⭐⭐⭐ **为什么必须有**：真机报的是
#   `JS 错误：TypeError: undefined is not an object (evaluating 'Packages.cn.hutool')`
#   ⇒ 这次修的是**引擎的 Packages 前奏**（不是站方源）
#   ⇒ 下一个人（或下一个我）很容易「顺手清理」掉这段垫层 ⇒ 故障静默复发
#   ⇒ 所以每个变异都对应一种「把修复改回去」的方式，门禁**必须红**⭐⭐⭐
#
# ⚠️ 变异脚本会**真的改源码** ⇒ 跑之前必须 commit（否则改坏的东西会留在工作区）⭐⭐⭐
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

GATE="test/packages-hutool.test.js"
PRELUDE="LegadoEngine/Sources/ChaiyueEngine/JS/JSPrelude.swift"

TMP="$(mktemp -d)"
cp "$PRELUDE" "$TMP/JSPrelude.swift.bak"
restore() { cp "$TMP/JSPrelude.swift.bak" "$PRELUDE"; }
trap 'restore; rm -rf "$TMP"' EXIT

pass=0; fail=0
ok() { if [ "$1" = "0" ]; then pass=$((pass+1)); echo "  ✓ $2"; else fail=$((fail+1)); echo "  ✗ $2"; fi; }

run_mutation() {  # $1=名字 $2=说明 $3=python 脚本文件
  python3 "$3" || { ok 1 "$1：变异脚本自己跑挂了（代码与脚本不同步）"; return; }
  if node "$GATE" > "$TMP/out.txt" 2>&1; then
    ok 1 "⭐⭐⭐ **$1 后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
  else
    ok 0 "⭐ $1 后门禁红了 ⇒ $2 被钉住"
    grep -E "✗" "$TMP/out.txt" | head -3 | sed 's/^/     /'
  fi
  restore
}

echo "=== 变异测试：Hutool 垫层门禁必须抓得住「把垫层改回去」 ==="

echo "▶ [①] 基线（未变异）"
if node "$GATE" > "$TMP/base.txt" 2>&1; then
  ok 0 "基线：门禁通过"
else
  ok 1 "基线：门禁本来就不绿（先修好再来做变异）"
  tail -30 "$TMP/base.txt" | sed 's/^/     /'
  echo "通过 $pass / 失败 $fail"; exit 1
fi

cat > "$TMP/mA.py" <<'PY'
p = "LegadoEngine/Sources/ChaiyueEngine/JS/JSPrelude.swift"
s = open(p, encoding="utf-8").read()
old = "        cn: { hutool: __hProxy('cn.hutool', HutoolRaw) },\n"
assert old in s, "没找到 cn 这一层"
open(p, "w", encoding="utf-8").write(s.replace(old, "", 1))
print("     （Packages.cn 这一层被删了 ⇒ 回到 build352 的样子）")
PY
echo "▶ [②] 变异 A：把 Packages.cn 这一层删掉（★ 就是 build352 的故障态）"
run_mutation "变异 A" "「Packages.cn.hutool 必须在位」" "$TMP/mA.py"

cat > "$TMP/mB.py" <<'PY'
p = "LegadoEngine/Sources/ChaiyueEngine/JS/JSPrelude.swift"
s = open(p, encoding="utf-8").read()
old = "md5Hex: function (v) { return __hDigestHex('MD5', v); },"
assert old in s, "没找到 md5Hex"
new = "md5Hex: function (v) { return 'deadbeefdeadbeefdeadbeefdeadbeef'; },"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （md5 返回假值 ⇒ 站方签名/令牌算错）")
PY
echo "▶ [③] 变异 B：md5 返回假值（★ 能算但算错 ⇒ 静默更坏）"
run_mutation "变异 B" "「摘要必须跟真值一致」" "$TMP/mB.py"

cat > "$TMP/mC.py" <<'PY'
p = "LegadoEngine/Sources/ChaiyueEngine/JS/JSPrelude.swift"
s = open(p, encoding="utf-8").read()
old = "      function __hProxy(at, obj) {\n        if (typeof Proxy !== 'function') return obj;"
assert old in s, "没找到 __hProxy"
new = "      function __hProxy(at, obj) {\n        if (true) return obj;"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （命名空间/类的代理全失效 ⇒ 未知类又变 undefined ⇒ 白修）")
PY
echo "▶ [④] 变异 C：把降级代理关掉（★ 站方换个版本又报同一个错）"
run_mutation "变异 C" "「未知 API 必须降级，不能打死 jsLib」" "$TMP/mC.py"

cat > "$TMP/mD.py" <<'PY'
p = "LegadoEngine/Sources/ChaiyueEngine/JS/JSPrelude.swift"
s = open(p, encoding="utf-8").read()
old = "encodeStr: function (v) { return N.base64Encode(__hBytes(v), 0); },"
assert old in s, "没找到 encodeStr"
new = "encodeStr: function (v) { return String(v); },"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （base64 编成明文 ⇒ 站方令牌算错）")
PY
echo "▶ [⑤] 变异 D：base64 编码返回明文"
run_mutation "变异 D" "「base64 必须跟真值一致」" "$TMP/mD.py"

cat > "$TMP/mE.py" <<'PY'
p = "LegadoEngine/Sources/ChaiyueEngine/JS/JSPrelude.swift"
s = open(p, encoding="utf-8").read()
old = "            if (prop in t) return t[prop];\n            return __hStub(at + '.' + String(prop));"
assert old in s, "没找到 __hProxy 的兜底"
new = "            if (prop in t) return t[prop];\n            return undefined;"
# 只改 __hProxy 里那一处（最后一处），__hStub 自己的递归兜底不动
idx = s.rfind(old)
assert idx > 0, "没找到最后一处兜底"
s = s[:idx] + new + s[idx+len(old):]
open(p, "w", encoding="utf-8").write(s)
print("     （未知方法不再降级 ⇒ 站方调新 API 时整个 jsLib 又挂）")
PY
echo "▶ [⑥] 变异 E：未知方法不再降级（直接 undefined）"
run_mutation "变异 E" "「未知方法必须降级为空串」" "$TMP/mE.py"

cat > "$TMP/mF.py" <<'PY'
p = "LegadoEngine/Sources/ChaiyueEngine/JS/JSPrelude.swift"
s = open(p, encoding="utf-8").read()
old = "encryptBase64: function (data) { return N.base64Encode(crypt(data, true), 0); },"
assert old in s, "没找到 encryptBase64"
new = "encryptBase64: function (data) { return String(data); },"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （AES 加密返回明文 ⇒ 站方签名算错）")
PY
echo "▶ [⑦] 变异 F：AES 加密返回明文"
run_mutation "变异 F" "「对称加密必须跟真值一致」" "$TMP/mF.py"

echo "▶ [⑧] 复原后必须恢复绿"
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
