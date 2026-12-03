# 交付说明 · build363 —— 挑线路也进串行队列

> build 号 **362 → 363** ｜ 交付物：`QingYue-build363.zip` / `QingYue-build363-noprov.zip`
> 日期：2026-12-03 ｜ 上一版：build362（删保守合并 + 登录 op 串行）

---

## 0. 一句话

把登录页「挑最快线路」（`ensureFastLine`）也接进串行队列 —— 它会写源变量，
以前会和登录 op 并发互相盖。**build362 里对「重启掉登录」真正要紧的两处修复都在**，这一版只是补上最后一个并发源。

## 1. ✅ 这一版做了什么

- `ensureFastLine` 进 `LoginOpQueue`（排队 ⇒ 前一个 op 彻底结束才跑它）⭐⭐⭐
- ⚠️ 顺带修了我自己一个**编译错**：`LoginOpQueue.shared.run` 是 `throws`，
  而 `ensureFastLine` 不抛 ⇒ 要 `try?` + 兜底空串（★ CI 实锤：`call can throw, but it is not marked with 'try'`）⭐⭐⭐

## 2. 📋 门禁与实测

- `source-storage-unify` 门禁 + 行为探针：绿（这一版只改 `SourceService` 一处）
- CI：**绿**；二进制自证 `CFBundleVersion=363`
- ⚠️ 交付过程如实记录：这一版 CI 被 GitHub 的 macOS runner **取消了两次**（队列挤）⇒ 重触发后成功

## 3. ⚠️ 还剩什么

- **形态扫描 + 污染迁移**（`StationVarForm` 254 行）—— 唯一没删的自研语义（守着 2026-10-27 真机的 403 无效JWT）
  ⇒ 删它要连带改 6 个源文件 + **重写 3 个测试**（`station-var-form-test.swift` 27 处引用）⇒ 单独一轮 ⭐⭐⭐

## 4. ⚠️ 真机待验（攒了几版）

1. **换令牌 / 退出登录**（build362 起生效）：重新登录换令牌 ⇒ 立刻生效；「退出登录」⇒ 真正清掉 ⭐⭐⭐
2. **build352**：玻璃底边那条高光线消失没有
3. **build354**：详情页「类型」三段选择器（自动/小说/漫画）
4. **build356**：发现页人头图标点了弹登录窗

## 5. 📦 交付物

- `QingYue-build363.zip`（含 build363.ipa，带空描述文件，给巨魔/爱思这类工具直接装）
- `QingYue-build363-noprov.zip`（去掉伪造描述文件，给全能签自己签）
