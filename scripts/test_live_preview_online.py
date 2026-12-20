#!/usr/bin/env python3
"""直播预览在线人数/点开进房/海报封面匹配/标题不遮挡。"""
import pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
home = (root / "dou-yixia/DDHomeLayouts.swift").read_text()
feed = (root / "dou-yixia/DouyinFeedView.swift").read_text()
checks = [
    ("直播预览只显在线人数", "人在看" in home and "在线人数暂时没拉到" in home),
    ("直播四项虚假数据不显", home.index("if item.live != nil {") < home.index('previewStat("heart.fill"')),
    ("点开带房间id", 'onImmersive("live", item.live?.roomID)' in home),
    ("沉浸页直接进房", feed.count("live.open(room)") >= 2 and "直接进这一间" in feed),
    ("海报封面与视频同源", "if let item {" in home and "封面用该条自己的封面" in home),
    ("对应校验不放宽", ">= 0.4" not in home and ">= 0.6" in home),
    ("官方封面优先于首帧", "[cover, coverAlt, images.first, author.avatar]" in home),
    ("封面换址重载", 'item.id + "|" + (item.coverURLs.first' in home),
    ("页码不压标题", ".padding(.trailing, 16)" in home and ".padding(.bottom, 36)" in home),
]
bad = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(("PASS " if ok else "FAIL ") + n)
sys.exit(1 if bad else 0)
