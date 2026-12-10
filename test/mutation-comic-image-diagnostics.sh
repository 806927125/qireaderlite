#!/usr/bin/env bash
# ============================================================
# ===== 变异测试：漫画取图门禁必须抓得住「把诊断/超时改回去」 =====
#
# 跑法：bash test/mutation-comic-image-diagnostics.sh
#
# 每个变异 = 一种「把这次修复改回去」的方式：
#   ① 取图不套超时      ⇒ 站方图床卡住时页面无限转圈
#   ② 响应不打日志      ⇒ 分不清「请求挂住」还是「拿到了但解不开」
#   ③ 取图失败不记原因  ⇒ 真机无从定案
#   ④ 失败不记成失败    ⇒ 格子一直转圈、没有重试按钮
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

GATE="test/comic-image-diagnostics.test.js"
MODEL="LegadoEngine/Sources/ChaiyueReader/Media/Comic/ComicModel.swift"
ANALYZE="LegadoEngine/Sources/ChaiyueEngine/Network/AnalyzeUrl.swift"
WEBBOOK="LegadoEngine/Sources/ChaiyueEngine/Engine/WebBook.swift"

TMP="$(mktemp -d)"
cp "$MODEL" "$TMP/model.bak"
cp "$ANALYZE" "$TMP/analyze.bak"
cp "$WEBBOOK" "$TMP/webbook.bak"
# ⚠️⚠️⚠️ **备份列表必须覆盖【每一个会被变异改到的文件】**（2026-12-10 实测踩坑）
#   ⇒ 漏了 ComicChrome.swift ⇒ 变异 F 改完没还原 ⇒ **源码被留在变异态**（门禁基线当场变红）
CHROME="LegadoEngine/Sources/ChaiyueReader/Media/Comic/ComicChrome.swift"
cp "$CHROME" "$TMP/chrome.bak"
restore() { cp "$TMP/model.bak" "$MODEL"; cp "$TMP/analyze.bak" "$ANALYZE"; cp "$TMP/webbook.bak" "$WEBBOOK"; cp "$TMP/chrome.bak" "$CHROME"; }
trap 'restore; rm -rf "$TMP"' EXIT

pass=0; fail=0
ok() { if [ "$1" = "0" ]; then pass=$((pass+1)); echo "  ✓ $2"; else fail=$((fail+1)); echo "  ✗ $2"; fi; }

run_mutation() {  # $1=名字 $2=说明 $3=python 脚本文件
  python3 "$3" || { ok 1 "$1：变异脚本自己跑挂了（代码与脚本不同步）"; return; }
  if node "$GATE" > "$TMP/out.txt" 2>&1; then
    ok 1 "**$1 后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
  else
    ok 0 "$1 后门禁红了 ⇒ $2 被钉住"
    grep -E "✗" "$TMP/out.txt" | head -3 | sed 's/^/     /'
  fi
  restore
}

echo "=== 变异测试：漫画取图门禁必须抓得住「把诊断/超时改回去」 ==="

echo "▶ [①] 基线（未变异）"
if node "$GATE" > "$TMP/base.txt" 2>&1; then
  ok 0 "基线：门禁通过"
else
  ok 1 "基线：门禁本来就不绿（先修好再来做变异）"
  tail -30 "$TMP/base.txt" | sed 's/^/     /'
  echo "通过 $pass / 失败 $fail"; exit 1
fi

cat > "$TMP/mA.py" <<'PY'
p = "LegadoEngine/Sources/ChaiyueReader/Media/Comic/ComicModel.swift"
s = open(p, encoding="utf-8").read()
old = "let data = try await withTimeout(.seconds(25)) { try await session.imageData(src, chapter: page.chapter) }"
assert old in s, "没找到取图超时"
new = "let data = try await session.imageData(src, chapter: page.chapter)"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （取图不套超时 ⇒ 图床卡住时页面无限转圈）")
PY
echo "▶ [②] 变异 A：取图不套超时"
run_mutation "变异 A" "「取图必须有比引擎更短的超时」" "$TMP/mA.py"

cat > "$TMP/mB.py" <<'PY'
p = "LegadoEngine/Sources/ChaiyueEngine/Network/AnalyzeUrl.swift"
s = open(p, encoding="utf-8").read()
old = 'session.env.log(session.source.key, "← " + String(res.statusCode)'
assert old in s, "没找到响应日志"
open(p, "w", encoding="utf-8").write(s.replace(old, "let _ = String(res.statusCode)", 1))
print("     （响应不打日志 ⇒ 分不清请求挂住还是解不开）")
PY
echo "▶ [③] 变异 B：响应不打日志"
run_mutation "变异 B" "「响应必须打状态码 + 字节数」" "$TMP/mB.py"

cat > "$TMP/mC.py" <<'PY'
p = "LegadoEngine/Sources/ChaiyueEngine/Engine/WebBook.swift"
s = open(p, encoding="utf-8").read()
old = 'session.env.log(session.source.key, "[图片] 失败 " + String(describing: error).prefix(160))'
assert old in s, "没找到取图失败日志"
open(p, "w", encoding="utf-8").write(s.replace(old, "", 1))
print("     （取图失败不记原因 ⇒ 真机无从定案）")
PY
echo "▶ [④] 变异 C：取图失败不记原因"
run_mutation "变异 C" "「取图失败必须进日志」" "$TMP/mC.py"

cat > "$TMP/mD.py" <<'PY'
p = "LegadoEngine/Sources/ChaiyueReader/Media/Comic/ComicModel.swift"
s = open(p, encoding="utf-8").read()
old = "failures.insert(page)"
assert old in s, "没找到失败记录"
open(p, "w", encoding="utf-8").write(s.replace(old, "_ = page", 1))
print("     （失败不记成失败 ⇒ 格子一直转圈、没有重试按钮）")
PY
echo "▶ [⑤] 变异 D：失败不记成失败"
run_mutation "变异 D" "「取图失败要记成失败（出重试按钮）」" "$TMP/mD.py"

cat > "$TMP/mE.py" <<'PY'
p = "LegadoEngine/Sources/ChaiyueReader/Media/Comic/ComicModel.swift"
s = open(p, encoding="utf-8").read()
old = "diagLines.append(line)"
assert old in s, "没找到诊断写入"
open(p, "w", encoding="utf-8").write(s.replace(old, "_ = line // 变异：不再记录", 1))
print("     （不再记录取图诊断 ⇒ 用户没法一键复制排查信息）")
PY
echo "▶ [⑥] 变异 E：不再记录取图诊断"
run_mutation "变异 E" "「每张图都要记诊断」" "$TMP/mE.py"

cat > "$TMP/mF.py" <<'PY'
p = "LegadoEngine/Sources/ChaiyueReader/Media/Comic/ComicChrome.swift"
s = open(p, encoding="utf-8").read()
old = 'Label("复制取图诊断", icon: "doc.on.doc")'
assert old in s, "没找到复制诊断菜单项"
open(p, "w", encoding="utf-8").write(s.replace(old, 'Label("刷新本章", icon: "arrow.clockwise")', 1))
print("     （菜单里没有一键复制诊断 ⇒ 用户还是得自己翻日志）")
PY
echo "▶ [⑦] 变异 F：删掉「复制取图诊断」菜单项"
run_mutation "变异 F" "「漫画里必须能一键复制取图诊断」" "$TMP/mF.py"

cat > "$TMP/mG.py" <<'PY'
p = "LegadoEngine/Sources/ChaiyueEngine/Network/AnalyzeUrl.swift"
s = open(p, encoding="utf-8").read()
old = "domain = URLUtils.subDomain(url)"
assert old in s, "没找到 cookie 域名判定"
new = "domain = URLUtils.subDomain(session.source.key.isEmpty ? url : session.source.key)"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （又按源站域名取 cookie ⇒ 站方 cookie 串到第三方图床 ⇒ 图床回 449 字节报错）")
PY
echo "▶ [⑧] 变异 G：cookie 又按源站域名取"
run_mutation "变异 G" "「cookie 不许跨站串」" "$TMP/mG.py"

cat > "$TMP/mH.py" <<'PY'
p = "LegadoEngine/Sources/ChaiyueEngine/Engine/WebBook.swift"
s = open(p, encoding="utf-8").read()
old = "if !Self.looksLikeImage(data) {"
assert old in s, "没找到非图片判定"
new = "if false {"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （不是图片也不打正文 ⇒ 拿回来是啥永远不知道）")
PY
echo "▶ [⑨] 变异 H：非图片响应不打正文"
run_mutation "变异 H" "「非图片响应必须打正文」" "$TMP/mH.py"

cat > "$TMP/mI.py" <<'PY'
p = "LegadoEngine/Sources/ChaiyueEngine/Engine/WebBook.swift"
s = open(p, encoding="utf-8").read()
old = "if let bare = try? Self.fetchBareImage(url, session: session), Self.looksLikeImage(bare) {"
assert old in s, "没找到裸请求兜底"
new = "if let bare: Data = nil, Self.looksLikeImage(bare) {"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （不兜底 ⇒ 站方图床拒了带头的请求时，图片就一直出不来）")
PY
echo "▶ [⑩] 变异 I：不兜底裸请求"
run_mutation "变异 I" "「不是图必须换裸请求再试」" "$TMP/mI.py"

echo "▶ [⑪] 复原后必须恢复绿"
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
