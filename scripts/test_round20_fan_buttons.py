#!/usr/bin/env python3
"""第二十轮追加：视频/消息包围扇形按钮、展开回收、消息外圈命中与搜索卡顿。"""
import math, pathlib
root = pathlib.Path(__file__).resolve().parent.parent
dock = (root / "dou-yixia/DYNavigationDock.swift").read_text()
feed = (root / "dou-yixia/DouyinFeedView.swift").read_text()
msgs = (root / "dou-yixia/DouyinMessages.swift").read_text()

checks = [
    ("共用回弹动效", "dampingFraction: 0.62" in dock and "struct DYFanItemModifier" in dock),
    ("外圈按压回弹", "struct DYFanPressStyle" in dock and "configuration.isPressed ? 0.86 : 1" in dock),
    ("收起态外圈不吃触摸", ".allowsHitTesting(expanded)" in dock),
    ("视频内圈搜索", 'accessibilityIdentifier("douyin.rail.searchToggle")' in feed and "railMainTap" in feed),
    ("视频展开点内圈回收", "if railExpanded {\n            collapseRail()" in feed),
    ("视频收起轻点搜索", "} else {\n            onSearch()" in feed),
    ("视频外圈四项顺序", all(x in feed for x in ['angle: 180, id: "douyin.like"', 'angle: 150, id: "douyin.collect"',
                                                  'angle: 120, id: "douyin.comments"', 'angle: 90, id: "douyin.share"'])),
    ("视频外圈带数字", "count: item.stats.digg" in feed and "count: item.stats.collect" in feed
     and "count: item.stats.comment" in feed and "count: item.stats.share" in feed),
    ("视频簇命中范围", ".frame(width: 340, height: 340)" in feed and ".padding(-141)" in feed),
    ("视频扇形不遮挡", 2 * 124 * math.sin(math.radians(15)) > 56),
    ("消息展开点内圈回收", "if showCategoryFan {\n            collapseCategoryFan()\n            return" in msgs),
    ("消息收起轻点搜索", "openMessageSearch()" in msgs and "closeMessageSearch()" in msgs),
    ("消息簇命中范围", ".frame(width: 408, height: 408)" in msgs and ".position(x: geo.size.width - 43" in msgs and ".padding(-175)" not in msgs),
    ("消息外圈常驻回弹", "DYFanItemModifier(expanded: showCategoryFan" in msgs and "radius: 174" in msgs),
    ("消息外圈玻璃在标签内", ".ddLiquidGlassFan(expanded: showCategoryFan)\n            .contentShape(Circle())" in msgs),
    ("搜索聚焦延后", ".milliseconds(240)" in msgs and "messageSearchFocused = true" in msgs),
    ("搜索过滤防抖", "appliedMessageSearchText" in msgs and ".milliseconds(180)" in msgs),
    ("搜索框实色底", "DDPalette.elevated, in: .capsule" in msgs),
    ("长按短拖口径保持", "press.minimumPressDuration = 0.45" in dock and "hypot(t.x, t.y) > 8" in dock),
]
failed = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(("PASS " if ok else "FAIL ") + n)
raise SystemExit(1 if failed else 0)
