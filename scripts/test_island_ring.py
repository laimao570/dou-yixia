#!/usr/bin/env python3
"""灵动岛进度圈已删除（第六轮）：设置项和彩虹圈都不在；灵动岛位置读取保留给弹幕入口避让。不联网、不编译。"""
from pathlib import Path
import sys
R = Path(__file__).resolve().parents[1] / "dou-yixia"
ring = (R / "DYIslandRing.swift").read_text()
feed = (R / "DouyinFeedView.swift").read_text()
settings = (R / "DYSettingsScreen.swift").read_text()
fails = 0
def check(ok, msg):
    global fails
    print(("PASS " if ok else "FAIL ") + msg); fails += 0 if ok else 1
check("灵动岛进度圈" not in settings and "islandRing" not in settings, "设置里没有灵动岛进度圈")
check("DYIslandProgressRing" not in feed and "showsIslandRing" not in feed, "播放页不再画彩虹圈")
check("DYIslandProgressRing" not in ring and "douyin_island_ring" not in ring, "进度圈实现与偏好已删")
check("rect.minY > 4, rect.width > rect.height * 2" in ring, "刘海不算灵动岛（位置读取保留）")
check("window.convert(rect, from: screen.fixedCoordinateSpace)" in ring, "横屏时转到当前方向")
check("DYDuoStatusPrefs" in ring, "Duo 时间/电池设置保留")
sys.exit(1 if fails else 0)
