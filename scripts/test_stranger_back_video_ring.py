#!/usr/bin/env python3
"""陌生人页单返回键 + 视频悬浮菜单（中心作者头像、半包围四项）自检。"""
import math
from pathlib import Path

root = Path(__file__).resolve().parent.parent
msgs = (root / "dou-yixia/DouyinMessages.swift").read_text(encoding="utf-8")
feed = (root / "dou-yixia/DouyinFeedView.swift").read_text(encoding="utf-8")
home = (root / "dou-yixia/DDHomeLayouts.swift").read_text(encoding="utf-8")
dock = (root / "dou-yixia/DYNavigationDock.swift").read_text(encoding="utf-8")
checks = []
def ck(label, ok): checks.append((label, bool(ok)))

# 陌生人/分类页：右上角工具栏返回只在分栏保留，单栏收起导航栏内容上拉
ck("单栏无右上重复返回", "if sidebarVisible, navigation.category != nil, !navigation.isChat" in msgs)
ck("单栏导航栏收起上拉", "toolbarVisibility(navigation.hasDetail && !sidebarVisible ? .hidden : .visible, for: .navigationBar)" in msgs)
ck("左上返回玻璃圆钮", msgs.count(".ddLiquidGlassCircle()") >= 2 and 'accessibilityIdentifier("douyin.messages.back")' in msgs)

# 视频：经典页无竖排胶囊/系统竖栏互动，改中心作者头像半包围菜单
classic = feed[feed.index("struct DYClassicVideoPage"):feed.index("private struct DYVideoInteractionCluster")]
cluster = feed[feed.index("private struct DYVideoInteractionCluster"):feed.index("enum DYFormat")]
dock_src = dock
ck("经典页无竖排胶囊", "actionCapsule" not in classic and "toolbarActions" not in classic)
ck("经典页不发布竖栏互动", "DYActiveVideoActionsKey" not in classic)
ck("菜单组件两页共用", feed.count("DYVideoInteractionCluster(") == 2
   and 'accessibilityIdentifier("douyin.video.interactionCluster")' in cluster)
ck("中心只显示作者头像", "centerAvatar" in cluster and "avatarImage" in cluster
   and 'accessibilityIdentifier("douyin.author.avatar")' in cluster)
ck("中心无加号无关注角标", "followBadge" not in cluster and "DYAuthorFollowMark" not in cluster
   and "plus" not in cluster)
ck("中心轻点进作者主页", "onTap: centerTap" in cluster and "onAuthor()" in cluster)
ck("中心不是搜索", "magnifyingglass" not in cluster and "douyin.rail.searchToggle" not in cluster)
order = [cluster.index(f'name: "{n}"') for n in ["点赞", "评论", "收藏", "转发"]]
ck("半包围自上而下顺序", order == sorted(order))
for ident in ["douyin.like", "douyin.comments", "douyin.collect", "douyin.share"]:
    ck(f"标识-{ident}", ident in cluster)
ck("无更多外圈项", 'name: "更多"' not in cluster and "douyin.more" not in cluster)
ck("半包围角", "angles: [Double] = [90, 150, 210, 270]" in cluster)
ck("半包围半径74", "radius: CGFloat = 74" in cluster)
ck("外圈小圆46", "frame(width: 46, height: 46)" in cluster)
# 几何：左半圆（x<=0）、自上而下 y 递增、相邻不重叠、外圈不压中心
pts = [(math.cos(math.radians(a)) * 74, -math.sin(math.radians(a)) * 74) for a in [90, 150, 210, 270]]
ck("左半包围不往屏外", all(x <= 0.001 for x, _ in pts))
ck("自上而下", [y for _, y in pts] == sorted(y for _, y in pts))
ck("相邻不重叠", 2 * 74 * math.sin(math.radians(30)) > 46)
ck("外圈不压中心", 74 > 29 + 23)
# 命中：四个圆心全命中、中心不命中、右半圆空白不命中
def hit(off, angles, radius, inner, maxd):
    if math.hypot(*off) <= inner: return None
    best, bd = None, 1e9
    for i, a in enumerate(angles):
        cx, cy = math.cos(math.radians(a)) * radius, -math.sin(math.radians(a)) * radius
        d = math.hypot(off[0] - cx, off[1] - cy)
        if d < bd: best, bd = i, d
    return best if bd <= maxd else None
angles = [90, 150, 210, 270]
ck("四圆心全命中", all(hit((math.cos(math.radians(a)) * 74, -math.sin(math.radians(a)) * 74), angles, 74, 42, 42) == i for i, a in enumerate(angles)))
ck("中心不命中", hit((0, 0), angles, 74, 42, 42) is None)
ck("右半圆空白不命中", hit((74, 0), angles, 74, 42, 42) is None)
# 流畅度：状态在组件内、静态玻璃、松手立即触发、长按等待缩短、滑选节流
ck("菜单状态不惊动整页", "@State private var expanded" in cluster
   and "fanExpanded" not in classic and "railExpanded" not in feed)
ck("外圈静态玻璃零采样", ".ddLiquidGlassCircle()" in cluster and "ddLiquidGlassFan" not in cluster)
ck("松手立即触发无300ms延迟", "Task.sleep" not in cluster and "select(hit, burst: true)" in cluster)
ck("长按等待0.22", "holdDuration: 0.22" in cluster and "holdDuration: TimeInterval = 0.35" in dock_src)
ck("滑选回调2pt节流", "lastSentScrubOffset" in dock_src and ">= 2 else { return }" in dock_src)
ck("外圈无图标文字阴影", ".shadow(color: .black.opacity(0.45)" not in cluster)
ck("长按松手自动收回", "长按松手一律自动收回" in cluster and "保持展开" not in cluster)
ck("拖动牵引动效", "pullTowardFinger" in cluster and "pullOffset" in dock_src)
ck("点赞收藏也收回", cluster.count("collapse()") >= 4)
ck("首页底栏搜索让位", "showsSearch: mainTab != .home" in feed)

# 外围继续收缩：主页/底栏/上游四项 124→104，消息五项 152→130
ck("主页外圈104", "homeFanRadius: CGFloat = 104" in home)
ck("底栏外圈104", "channelFanRadius: CGFloat { 104 }" in dock)
ck("消息外圈74与视频统一", "fanRadius: CGFloat = 74" in msgs)

failed = [label for label, ok in checks if not ok]
for label, ok in checks:
    print(("PASS " if ok else "FAIL ") + label)
print(f"{len(checks)-len(failed)}/{len(checks)} passed")
raise SystemExit(1 if failed else 0)
