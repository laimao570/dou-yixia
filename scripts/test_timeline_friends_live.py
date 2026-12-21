#!/usr/bin/env python3
"""朋友/直播朋友圈时间线排版（洋洋 2026-12-21）：三布局共用，
推荐/关注排版不变，点按走原 open()，直播真实帧不回退静态海报。"""
import pathlib, sys
r = pathlib.Path(__file__).resolve().parent.parent
h = (r / "dou-yixia/DDHomeLayouts.swift").read_text()
row = h[h.index("private struct DDTimelineRow"):]
checks = [
    ("三布局朋友直播走时间线", "if homeSection == .friends || homeSection == .live" in h
     and "if layout == .douyin { ncatHome } else { timelineList }" in h),
    ("Netflix海报下换时间线", "} else if homeSection == .friends || homeSection == .live {\n                    timelineList" in h),
    ("推荐关注排版不变", "case .youtube: youtubeList" in h and "case .bilibili: bilibiliGrid" in h
     and "thumbRows" in h),
    ("页签顺序推荐关注朋友直播", "case recommend, follow, friends, live" in h),
    ("点按走原open整间交接", "action: { open(item) }" in h
     and "DDHomeLayout.pendingLiveRoom = live.room" in h),
    ("头像40圆角方在左", "DDLayoutAvatar(url: item.author.avatar, size: 40, rounded: true)" in row),
    ("名字17蓝灰随系统", ".system(size: 17, weight: .semibold)" in row and "scheme == .dark" in row),
    ("文案17最多四行", ".system(size: 17)" in row and ".lineLimit(4)" in row),
    ("媒体大图竖240横满列圆角6", "mediaAspect >= 1 ? .infinity : 240" in row
     and ".clipShape(.rect(cornerRadius: 6))" in row and "completeFrame: true" in row),
    ("来源时间在底部", '"直播 · \\(v) 人在看"' in row and "item.publicationText()" in row
     and '"特别关注"' in row and '"互相关注"' in row),
    ("分隔线", "Rectangle()" in row and "DDPalette.separator" in row),
    ("直播不回退静态海报", "? [] // 直播不用静态海报" in h and "DDLayoutCover(item: item" in row),
    ("无帧诚实占位保留", "直播画面暂时没拉到" in h and "直播画面加载中" in h),
    ("不编造在线人数", 'return "直播"' in row),
]
bad = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(("PASS " if ok else "FAIL ") + n)
sys.exit(1 if bad else 0)
