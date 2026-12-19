#!/usr/bin/env python3
"""旧界面模式下线后：状态栏策略只剩直播间 / 沉浸两路，不再有概念模式藏时间 / 信号的遮罩窗口。不联网、不编译。"""
from pathlib import Path
import sys
root = Path(__file__).resolve().parents[1]
feed = (root / "dou-yixia" / "DouyinFeedView.swift").read_text()
app = (root / "dou-yixia" / "DouYixiaApp.swift").read_text()
ok = all([
    "var hidden: Bool { liveRoom || immersive }" in app,
    "DDStatusBarShield" not in app and "statusBar.concept" not in app,
    "concept" not in feed.lower(),
    ".statusBarHidden(statusBar.hidden)" in app,
    "DDStatusBarPolicy.shared.immersive" in feed,
])
print(("PASS" if ok else "FAIL") + " 状态栏只剩直播间/沉浸两路，无概念遮罩")
sys.exit(0 if ok else 1)
