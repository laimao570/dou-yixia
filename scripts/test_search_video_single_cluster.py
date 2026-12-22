#!/usr/bin/env python3
"""搜索点开视频右下双悬浮胶囊修复自检（1.4.1）。

根因：分页器预挂相邻页，相邻页的作者头像菜单共用同一份拖动偏移；
DYDraggableSearchButton 的窗口钳制把原位在屏外（下一页）的菜单中心
硬拉回当前屏右下，与当前页菜单叠成两套（录屏里下一条 862.0w 的
头像圆钮叠在当前条 456 的半包围菜单下方）。

修复两层：
1. 钳制只对原位在窗口内的圆钮生效，屏外原样保留偏移；
2. DYVideoInteractionCluster 只在当前页挂载，非当前页同尺寸占位。
"""
import math
from pathlib import Path

root = Path(__file__).resolve().parent.parent
feed = (root / "dou-yixia/DouyinFeedView.swift").read_text(encoding="utf-8")
dock = (root / "dou-yixia/DYNavigationDock.swift").read_text(encoding="utf-8")
extras = (root / "dou-yixia/DouyinExtras.swift").read_text(encoding="utf-8")
checks = []
def ck(label, ok): checks.append((label, bool(ok)))

# --- 1. 钳制不拉回屏外原位 ---
drag = dock[dock.index("struct DYDraggableSearchButton"):dock.index("/// 搜索圆钮手势层")]
ck("屏外原位不钳制", "baseCenter.y <= windowSize.height + r else { return raw }" in drag
   and "baseCenter.x >= -r" in drag)
ck("屏内仍钳制不出屏", "windowSize.width - r" in drag and "windowSize.height - bottomClearance - r" in drag)
ck("拖动位置仍持久化", "storedX = Double(final.width)" in drag and "storedY = Double(final.height)" in drag)

# 几何模拟：窗口 360x779，菜单 58，当前页原位右下、存下偏移拖到右下角
W, H, D = 360.0, 779.0, 58.0
r = D / 2 + 4
base = (W - 72 - D / 2, H - 82 - D / 2)          # 经典页 overlay 原位
stored = (W - r - base[0], H - r - base[1])     # 拖到最右下时存下的偏移
def applied(base_center, raw, clamp_offscreen):
    if clamp_offscreen or (-r <= base_center[0] <= W + r and -r <= base_center[1] <= H + r):
        cx = min(max(base_center[0] + raw[0], r), W - r)
        cy = min(max(base_center[1] + raw[1], r), H - r)
        return (cx, cy)
    return (base_center[0] + raw[0], base_center[1] + raw[1])

cur = applied(base, stored, clamp_offscreen=False)
nxt_old = applied((base[0], base[1] + H), stored, clamp_offscreen=True)
nxt_new = applied((base[0], base[1] + H), stored, clamp_offscreen=False)
prv_new = applied((base[0], base[1] - H), stored, clamp_offscreen=False)
ck("当前页菜单在屏内右下", r <= cur[0] <= W - r and r <= cur[1] <= H - r)
ck("旧钳制把下一页菜单拉回屏内（复现双胶囊）", nxt_old[1] <= H - r and abs(nxt_old[0] - cur[0]) < 1)
ck("新钳制下一页菜单整颗在屏外", nxt_new[1] - D / 2 >= H)
ck("新钳制上一页菜单整颗在屏外", prv_new[1] + D / 2 <= 0)
# 任意存下位置（当前页中心在屏内任意处）相邻页都整颗屏外
ok = True
for cx in (r, W / 2, W - r):
    for cy in (r, H / 2, H - r):
        raw = (cx - base[0], cy - base[1])
        n = applied((base[0], base[1] + H), raw, clamp_offscreen=False)
        p = applied((base[0], base[1] - H), raw, clamp_offscreen=False)
        ok &= n[1] - D / 2 >= H - 1e-9 and p[1] + D / 2 <= 1e-9
ck("任意拖动位置相邻页菜单都不进屏", ok)

# --- 2. 菜单只挂当前页 ---
cluster = feed[feed.index("private struct DYVideoInteractionCluster"):feed.index("enum DYFormat")]
ck("非当前页只占位不挂菜单", "if isActive {" in cluster and "clusterBody" in cluster
   and "Color.clear.frame(width: 58, height: 58)" in cluster)
ck("占位不吃触摸不进无障碍", ".allowsHitTesting(false)" in cluster and ".accessibilityHidden(true)" in cluster)
ck("菜单组件仍两页共用一套", feed.count("DYVideoInteractionCluster(") == 2)
ck("经典页 isActive=当前页", "isActive: isCurrent," in feed)
ck("上游页 isActive=当前页且评论未开", "isActive: isCurrent && !commentsOpen" in feed)
ck("搜索盖住时视频非当前", "isCurrent: isCurrent && !searchCoversVideo && !filterPresented" in feed)
# 功能不变：四项 + 头像进主页，无新按钮
for name in ["点赞", "评论", "收藏", "转发"]:
    ck(f"功能保留-{name}", f'name: "{name}"' in cluster)
ck("头像轻点进主页保留", "onTap: centerTap" in cluster and "onAuthor()" in cluster)
ck("无新增外圈项", sum(cluster.count(f"item(index: {i},") for i in range(9)) == 4)

# --- 3. 任一入口共用同一播放页（搜索/主页/关注/朋友/消息分享）---
ck("搜索结果开 DYListPlayer", "DYListPlayer(bridge: bridge, title: t.title, playback: t.playback," in extras)
ck("列表播放器每页 isCurrent 门控", "isCurrent: item.id == playback.currentID" in extras)
ck("搜索打开标记 presentsVideo", "state.presentsVideo = true" in extras)

# --- 4. 1.4.1 说明四处同步，优化条保留 ---
for f in ["dou-yixia/ODNotices.swift", "README.md", "CHANGES-KAI.md", "docs/releases/v1.4.1.md"]:
    s = (root / f).read_text(encoding="utf-8")
    ck(f"{f} 含修复条", "两套悬浮菜单" in s or "双悬浮菜单" in s)
    ck(f"{f} 优化条保留", "奈飞海报壁纸换高清原图" in s)

failed = [label for label, ok in checks if not ok]
for label, ok in checks:
    print(("PASS " if ok else "FAIL ") + label)
print(f"{len(checks)-len(failed)}/{len(checks)} passed")
raise SystemExit(1 if failed else 0)
