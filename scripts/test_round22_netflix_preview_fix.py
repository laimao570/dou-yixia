#!/usr/bin/env python3
"""第二十二轮追加：Netflix 点封面封面跟上/预览真播放/右方介绍不遮挡/数据横排。"""
import pathlib
root = pathlib.Path(__file__).resolve().parent.parent
home = (root / "DouDuo/DDHomeLayouts.swift").read_text()
checks = [
    ("重定向地址优先直连垫底", "[item.playSaver, item.play, item.playFast, item.playAlt]" in home),
    ("地址失败自动换候选", "advanceCandidate" in home and "item.status == .failed" in home
     and "candidates = urls" in home),
    ("不等缓冲尽快动", "automaticallyWaitsToMinimizeStalling = false" in home),
    ("切条就绪补报", "uiView.playerLayer.isReadyForDisplay" in home
     and "DispatchQueue.main.async { onReady() }" in home),
    ("预览封面同缓存尺寸", "DDLayoutCover(item: item, maxPixel: 420, aspect: 3 / 4)" in home),
    ("封面块按条身份", ".frame(width: 128, height: 171)\n                .id(item.id)" in home),
    ("缩略图按条身份", "thumbCell(item).id(item.id)" in home),
    ("切条清旧封面", "uiImage = memoryHit\n        failedAll = false" in home),
    ("标题两行左对齐", ".ddCardTitleTwoLines()" in home),
    ("作者一行滚动日期整段", "DDMarqueeText(text: item.author.name, font: .subheadline" in home and "layoutPriority(1)" in home),
    ("Netflix仅点赞放封面左下", "DDNetflixLikeBadge(item: item)" in home and "previewStat" not in home
),
    ("右列占满剩余宽", ".frame(maxWidth: .infinity, alignment: .leading)\n            }\n            .padding(12)" in home),
    ("静音循环保留", "AVPlayerLooper" in home and "player.isMuted = true" in home),
]
failed = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(("PASS " if ok else "FAIL ") + n)
raise SystemExit(1 if failed else 0)
