#!/usr/bin/env python3
"""朋友时间线加速（洋洋 2026-12-22）：刷新不等补拉、补拉目标 6 条、
时间线提前 8 条触发下一页、关注节流 0.4 秒、哨兵三布局兜底、
大图按 900 同键预取。"""
import pathlib, sys
r = pathlib.Path(__file__).resolve().parent.parent
h = (r / "dou-yixia/DDHomeLayouts.swift").read_text()
checks = [
    ("刷新补拉后台", "if homeSection == .friends { Task { await primeFriends() } }" in h),
    ("补拉目标6条", h.count("Self.friendSorted(m.items).count < 6") == 2
     and "count < 12" not in h),
    ("时间线提前8条", "let lookahead = (homeSection == .friends || homeSection == .live) ? 8 : 4" in h),
    ("关注节流0.4", "(c == .follow ? 0.4 : 1.5)" in h),
    ("哨兵时间线兜底", "if layout == .douyin || homeSection == .friends || homeSection == .live" in h),
    ("大图900预取", "let posterPixel = timeline ? 900 : 420" in h
     and "maxPixel: posterPixel" in h and "maxPixel: 144" in h),
    ("空状态口径不变", '"朋友还没有新作品"' in h and "friendsPriming" in h),
    ("海报切割铺满保留", "切割铺满（洋洋 2026-12-22）：scaledToFill" in h),
]
bad = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(("PASS " if ok else "FAIL ") + n)
sys.exit(1 if bad else 0)
