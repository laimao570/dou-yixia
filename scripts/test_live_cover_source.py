#!/usr/bin/env python3
"""直播封面溯源：room.cover=主播静态海报非直播画面，预览播真实HLS。"""
import pathlib,sys
r=pathlib.Path(__file__).resolve().parent.parent
h=(r/"dou-yixia/DDHomeLayouts.swift").read_text(); f=(r/"dou-yixia/DouyinFeedView.swift").read_text(); sp=(r/"dou-yixia/ShortVideoPlayer.swift").read_text()
checks=[
 ("直播预览不再被排除","guard item.live == nil else { return [] }" not in h),
 ("预览取房间HLS低清优先",'["SD2", "SD1", "HD1", "FULL_HD1"]' in h and "live.hls[$0]" in h),
 ("直播不用Looper","if isLive {" in h and "player.insert(avItem, after: nil)" in h),
 ("直播Referer", "liveAsset" in sp and "live.douyin.com" in sp),
 ("静态封面只垫底","静态封面只垫底" in h),
 ("卡片封面只认房间封面","[live?.cover, cover]" in h),
]
bad=[n for n,ok in checks if not ok]
for n,ok in checks: print(("PASS " if ok else "FAIL ")+n)
sys.exit(1 if bad else 0)
