#!/usr/bin/env python3
"""陌生人页单返回键 + 视频右下搜索中心环绕簇（无竖排）自检。"""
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

# 视频：经典页无竖排胶囊/系统竖栏互动，改搜索中心环绕
classic = feed[feed.index("struct DYClassicVideoPage"):]
ck("经典页无竖排胶囊", "actionCapsule" not in classic and "toolbarActions" not in classic)
ck("经典页不发布竖栏互动", "DYActiveVideoActionsKey" not in classic)
ck("互动簇存在", "interactionCluster" in classic and 'accessibilityIdentifier("douyin.video.interactionCluster")' in classic)
ck("中心搜索", 'accessibilityIdentifier("douyin.rail.searchToggle")' in classic and "fanMainTap" in classic)
for name in ["作者", "点赞", "评论", "收藏", "转发", "更多"]:
    ck(f"外圈-{name}", name in classic)
for ident in ["douyin.author.avatar", "douyin.like", "douyin.comments", "douyin.collect", "douyin.share", "douyin.more"]:
    ck(f"标识-{ident}", ident in classic)
ck("环绕半径78", "fanRadius: CGFloat = 78" in classic)
ck("六项环绕角", "fanAngles: [Double] = [150, 90, 30, -30, -90, -150]" in classic)
ck("外圈小圆46", classic.count("frame(width: 46, height: 46)") >= 2)
# 几何：相邻圆心距 > 直径，颗颗分开；外圈不压中心
ck("相邻不重叠", 2 * 78 * math.sin(math.radians(30)) > 46)
ck("外圈不压中心", 78 > 29 + 23)
# 命中：六个圆心全命中、中心不命中
def hit(off, angles, radius, inner, maxd):
    if math.hypot(*off) <= inner: return None
    best, bd = None, 1e9
    for i, a in enumerate(angles):
        cx, cy = math.cos(math.radians(a)) * radius, -math.sin(math.radians(a)) * radius
        d = math.hypot(off[0] - cx, off[1] - cy)
        if d < bd: best, bd = i, d
    return best if bd <= maxd else None
angles = [150, 90, 30, -30, -90, -150]
ck("六圆心全命中", all(hit((math.cos(math.radians(a)) * 78, -math.sin(math.radians(a)) * 78), angles, 78, 48, 48) == i for i, a in enumerate(angles)))
ck("中心不命中", hit((0, 0), angles, 78, 48, 48) is None)
ck("首页底栏搜索让位", "showsSearch: mainTab != .home" in feed)

# 外围继续收缩：主页/底栏/上游四项 124→104，消息五项 152→130
ck("主页外圈104", "homeFanRadius: CGFloat = 104" in home)
ck("底栏外圈104", "channelFanRadius: CGFloat { 104 }" in dock)
ck("上游外圈104", "railFanRadius: CGFloat = 104" in feed)
ck("消息外圈130", "fanRadius: CGFloat = 130" in msgs)

failed = [label for label, ok in checks if not ok]
for label, ok in checks:
    print(("PASS " if ok else "FAIL ") + label)
print(f"{len(checks)-len(failed)}/{len(checks)} passed")
raise SystemExit(1 if failed else 0)
