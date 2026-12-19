#!/usr/bin/env python3
"""第二十一轮追加：清透独立液态玻璃（图一）+ Netflix 缩略图/下方预览（图四）。"""
import pathlib, re
root = pathlib.Path(__file__).resolve().parent.parent
src = {p.name: p.read_text() for p in (root / "dou-yixia").glob("*.swift")}
theme, home = src["Theme.swift"], src["DDHomeLayouts.swift"]
feed, msgs = src["DouyinFeedView.swift"], src["DouyinMessages.swift"]
all_src = "\n".join(src.values())
checks = [
    ("清透底衬(22轮口径)", "glassBacking" in theme and "0.80" in theme),
    ("细描边高光", "glassStroke" in theme and "glassHighlight" in theme
     and theme.count("lineWidth: 0.8") >= 2),
    ("无融合容器", "GlassEffectContainer(spacing" not in all_src),
    ("视频扇形拉开", "radius: 142" in feed and ".frame(width: 340, height: 340)" in feed),
    ("消息扇形拉开", "radius: 174" in msgs and ".frame(width: 408, height: 408)" in msgs),
    ("扇形收起不采样保流畅", "expanded && DDLiquidGlass.enabled" in theme),
    ("发热低电量降级保留", "thermal != .serious" in theme and "isLowPowerModeEnabled" in theme),
    ("胶囊与搜索钮独立玻璃", "ddLiquidGlassCapsule()" in home and "ddLiquidGlassCircle()" in home),
    ("分类图标行分类行全删", all(x not in home for x in
        ["homeCategories", "categoryIconRow", "categorySection", "categoryPage", "fillCategoriesBySearch"])),
    ("仅每日推荐加全部", "heroCarousel" in home and 'Text("全部")' in home and 'Text("推荐")' in home),
    ("缩略图网格", "thumbRows" in home and "thumbCell" in home and "douyin.home.thumbs" in home),
    ("点封面下方出预览", "selectedPreviewID" in home and "previewCard(selected)" in home
     and '"netflix.preview"' in home),
    ("再点收起预览", "selectedPreviewID = selected ? nil : item.id" in home),
    ("预览封面标题作者数据", all(x in home for x in
        ["item.cardTitle", "item.author.name", "item.stats.digg", "item.stats.comment",
         "item.stats.collect", "item.stats.share"])),
    ("点预览进全屏", "previewPlayer.stop()" in home and "open(item)" in home and "点开全屏播放" in home),
    ("预览原地生成上方封面不动", 'proxy.scrollTo("netflix.preview"' not in home),
    ("去重每日不与全部重复", "claimed.formUnion(rowCache.daily.map" in home
     and "rowCache.all = uniqueFeed.filter" in home),
    ("长按分类菜单删", "showCategoryMenu" not in home),
    ("胶囊四项无设置", "douyin.bottomBar.settings" not in home
     and "douyin.bottomBar.settings" not in src["DYNavigationDock.swift"]
     and home.count("frame(maxWidth: 288)") == 1),
    ("右上齿轮保留进设置", "douyin.mine.settings" in src["DouyinExtras.swift"]
     and "gearshape" in src["DouyinExtras.swift"]),
    ("README同步", "全部缩略图" in (root / "README.md").read_text()),
]
failed = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(("PASS " if ok else "FAIL ") + n)
raise SystemExit(1 if failed else 0)
