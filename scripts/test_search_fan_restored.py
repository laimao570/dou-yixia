#!/usr/bin/env python3
"""右下搜索胶囊群（扇形展开）防误删：主页/经典底栏/消息三处必须都在。"""
from pathlib import Path
root = Path(__file__).resolve().parent.parent
checks = []
def has(file, needle, label):
    text = (root / file).read_text(encoding="utf-8")
    checks.append((label, needle in text))

# 卡片主页（Netflix/Bilibili/YouTube）
has("dou-yixia/DDHomeLayouts.swift", "homeFanCluster", "主页扇形群存在")
has("dou-yixia/DDHomeLayouts.swift", "if mainTab == .mine", "首页无搜索胶囊、我的保留扇形")
for t in ["推荐", "朋友", "直播", "搜索"]:
    has("dou-yixia/DDHomeLayouts.swift", f'homeFanItem(title: "{t}"', f"主页外圈-{t}")
has("dou-yixia/DDHomeLayouts.swift", 'accessibilityIdentifier("douyin.home.search")', "主页搜索钮标识")

# 经典底栏（视频页）
has("dou-yixia/DYNavigationDock.swift", "channelFanCluster", "经典底栏扇形群存在")
has("dou-yixia/DYNavigationDock.swift", "if tab != .messages, showsSearch", "经典底栏显示条件")
for t in ["推荐", "朋友", "直播", "搜索"]:
    has("dou-yixia/DYNavigationDock.swift", f'channelFanItem(title: "{t}"', f"经典外圈-{t}")
has("dou-yixia/DouyinFeedView.swift", "showsSearch: mainTab != .home", "首页互动簇中心搜索、底栏让位")

# 消息页：搜索内圈 + 系统/粉丝/互动/陌生人外圈（与视频菜单统一）
has("dou-yixia/DouyinMessages.swift", "floatingCategoryFan", "消息扇形群存在")
for t in ["系统", "粉丝", "互动", "陌生人"]:
    has("dou-yixia/DouyinMessages.swift", f'title: "{t}"', f"消息外圈-{t}")

failed = [label for label, ok in checks if not ok]
for label, ok in checks:
    print(("PASS " if ok else "FAIL ") + label)
print(f"{len(checks)-len(failed)}/{len(checks)} passed")
raise SystemExit(1 if failed else 0)
