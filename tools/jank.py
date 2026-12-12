#!/usr/bin/env python3
"""逐帧分析录屏：找「画面没动」的冻结帧（卡顿的**硬证据**，别靠肉眼猜）。

⭐ 2026-12-12 起因：用户报「漫画滑动掉帧」，但肉眼看录屏说不清卡在哪
  ⇒ 用它把 51fps 的录屏逐帧量了一遍：**15.8% 的帧画面完全没动**，
     滑动期间有 ~100ms 的停顿（正好是「图片到手 → 整条版面重排」的节奏）⭐⭐⭐

用法：
    python3 tools/jank.py <录屏.mp4> [起始秒] [结束秒]

输出：帧间差统计 / 冻结帧占比 / 连续冻结段（带时间戳）/ 每秒运动量（看是一阵一阵还是匀速）
"""

用法：python3 /workspace/tmp/wave/jank.py <mp4> [起始秒] [结束秒]
"""
import sys, subprocess, json
import numpy as np, cv2

path = sys.argv[1]
t0 = float(sys.argv[2]) if len(sys.argv) > 2 else 0.0
t1 = float(sys.argv[3]) if len(sys.argv) > 3 else 1e9

# ── 视频参数 ──
out = subprocess.run(['ffprobe', '-v', 'error', '-select_streams', 'v:0',
                      '-show_entries', 'stream=width,height,avg_frame_rate,nb_frames,duration',
                      '-of', 'json', path], capture_output=True, text=True).stdout
info = json.loads(out)['streams'][0]
w, h = int(info['width']), int(info['height'])
num, den = (info.get('avg_frame_rate') or '0/1').split('/')
fps = float(num) / float(den) if float(den) else 30.0
print(f"视频：{w}x{h}  fps≈{fps:.2f}  时长≈{float(info.get('duration') or 0):.2f}s  帧数≈{info.get('nb_frames')}")

cap = cv2.VideoCapture(path)
SCALE = 180.0 / max(w, h)          # 缩到长边 180，够判「有没有动」
frames, times = [], []
idx = 0
while True:
    ok, frame = cap.read()
    if not ok:
        break
    t = idx / fps
    idx += 1
    if t < t0:
        continue
    if t > t1:
        break
    small = cv2.resize(frame, None, fx=SCALE, fy=SCALE, interpolation=cv2.INTER_AREA)
    frames.append(cv2.cvtColor(small, cv2.COLOR_BGR2GRAY))
    times.append(t)
cap.release()
print(f"分析区间 {t0:.1f}s–{times[-1]:.1f}s，共 {len(frames)} 帧")

if len(frames) < 3:
    sys.exit(0)

diffs = []
for i in range(1, len(frames)):
    a, b = frames[i - 1].astype(np.int16), frames[i].astype(np.int16)
    diffs.append(float(np.mean(np.abs(a - b))))

arr = np.array(diffs)
med = float(np.median(arr))
print(f"帧间差：中位数 {med:.3f}  最大 {arr.max():.3f}  最小 {arr.min():.4f}")

# 冻结帧：与上一帧几乎一样（差 < 中位数的 8% 且绝对值很小）
thr = max(med * 0.08, 0.05)
frozen = [i for i, d in enumerate(diffs) if d < thr]
print(f"\n冻结阈值 = {thr:.3f} ⇒ 冻结帧 {len(frozen)} 个（占 {100*len(frozen)/len(diffs):.1f}%）")

# 连续冻结段
runs, cur = [], []
for i in frozen:
    if cur and i == cur[-1] + 1:
        cur.append(i)
    else:
        if cur:
            runs.append(cur)
        cur = [i]
if cur:
    runs.append(cur)
runs.sort(key=len, reverse=True)
print(f"连续冻结段 {len(runs)} 段，最长 {len(runs[0]) if runs else 0} 帧")
for r in runs[:12]:
    a, b = times[r[0]], times[r[-1] + 1]
    print(f"   {a:6.2f}s → {b:6.2f}s  连续 {len(r)} 帧没动（{(b-a)*1000:.0f}ms）")

# 每秒的运动量（相对中位数的比例）⇒ 看滑动是匀速还是一阵一阵
print("\n每秒的『运动量』（帧间差之和 / 中位数）：")
for sec in range(int(t0), int(times[-1]) + 1):
    idxs = [i for i, t in enumerate(times) if sec <= t < sec + 1]
    if len(idxs) < 2:
        continue
    seg = arr[idxs[0]:idxs[-1]]
    frozen_in = int((seg < thr).sum())
    print(f"   {sec:3d}s  运动 {seg.sum()/med:5.1f}  冻结 {frozen_in:2d} 帧  {'← 卡' if frozen_in >= 5 else ''}")
