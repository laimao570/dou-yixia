#!/usr/bin/env python3
"""横滑快进：要有预览 / 目标时间；进度画右下菜单外圈彩虹环，底部不再画进度条。"""
import pathlib, re, sys
root = pathlib.Path(__file__).resolve().parent.parent
p = (root / "dou-yixia" / "ShortVideoPlayer.swift").read_text()
feed = (root / "dou-yixia" / "DouyinFeedView.swift").read_text()
fails = []
def check(ok, msg):
    print(("PASS " if ok else "FAIL ") + msg)
    if not ok: fails.append(msg)

check("if seeking && !cleanScreen {\n                seekHUD" not in p, "快进预览不再被沉浸挡住")
check(re.search(r"if seeking \{\n\s+DDSeekReader", p) is not None, "拖动中显示预览和目标时间")
check("private func progressBar" not in p, "底部进度条已删")
check("DYMenuRainbowRingReader()" in feed and "DDMenuProgress.shared.update(" in p,
      "进度改画菜单外圈彩虹环")
sys.exit(1 if fails else 0)
