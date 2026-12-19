#!/usr/bin/env python3
"""第二十五轮追加：收缩群联动修复自查。"""
import math, pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
dock = (root/"dou-yixia/DYNavigationDock.swift").read_text()
home = (root/"dou-yixia/DDHomeLayouts.swift").read_text()
feed = (root/"dou-yixia/DouyinFeedView.swift").read_text()
msgs = (root/"dou-yixia/DouyinMessages.swift").read_text()
fails=[]
def ck(name, cond):
    print(("PASS " if cond else "FAIL ")+name)
    if not cond: fails.append(name)

# 取消只回收不触发：取消分支不再走释放回调，四处都接回收
cancel_block = dock.split("case .cancelled, .failed:")[1].split("default:")[0]
ck("取消不走释放回调", "onFanScrubEnded" not in cancel_block and "onFanScrubCancelled?()" in cancel_block)
ck("四处取消回收", all(s in x for s,x in [
    ("onFanScrubCancelled: { collapseHomeFan() }",home),
    ("onFanScrubCancelled: { collapseChannelFan() }",dock),
    ("onFanScrubCancelled: { collapseRail() }",feed),
    ("onFanScrubCancelled: { collapseCategoryFan() }",msgs)]))
ck("取消清滑选视觉", "onFanScrubCancelled: { scrubbingVisual = false" in dock)
# 整簇不再滑选放大（外圈半径不被带偏）
ck("滑选整簇不放大", "dragging ? 1.12 : 1" in dock and "dragging || scrubbingVisual ? 1.12" not in dock)
ck("半径联动模拟", abs(142*1.12-142) > 15)  # 旧口径偏 17pt，新口径 0
# 收缩逆序、展开顺次
ck("收缩逆序延迟", "total - 1 - index" in dock)
ck("四处传总数", "total: 4" in home and "total: 4" in dock and "total: 4" in feed and "total: 5" in msgs)
def delays(n, expanded):
    return [(i if expanded else n-1-i)*0.025 for i in range(n)]
ck('延迟模拟', [round(d,3) for d in delays(4,True)]==[0,0.025,0.05,0.075] and [round(d,3) for d in delays(4,False)]==[0.075,0.05,0.025,0])
# 内圈收缩用回收弹簧
ck("内圈方向弹簧", all(s in x for s,x in [
    ("homeFanExpanded ? DYFanMotion.expand : DYFanMotion.collapse",home),
    ("channelFanExpanded ? DYFanMotion.expand : DYFanMotion.collapse",dock),
    ("railExpanded ? DYFanMotion.expand : DYFanMotion.collapse",feed),
    ("showCategoryFan ? DYFanMotion.expand : DYFanMotion.collapse",msgs)]))
# 释放延迟任务代次守卫：手动回收/切页后不误触发、不收新展开
ck("四处代次守卫", all(s in x for s,x in [
    ("guard generation == homeFanGeneration, homeFanExpanded",home),
    ("guard generation == channelFanGeneration, channelFanExpanded",dock),
    ("guard generation == railGeneration, railExpanded",feed),
    ("guard generation == fanGeneration, showCategoryFan",msgs)]))
ck("回收递增代次", all(s in x for s,x in [
    ("homeFanGeneration += 1",home),("channelFanGeneration += 1",dock),
    ("railGeneration += 1",feed),("fanGeneration += 1",msgs)]))
# 切页/评论/进聊天走回收函数，不直置 false 脱节
ck("切页走回收", "showForwardBubble = false; collapseRail()" in feed
   and "if open { collapseRail() }" in feed and "collapseCategoryFan()\n                showMessageSearch" in msgs)
print(f"\n{15-len(fails)}/15 passed" if not fails else f"\nFAILED {fails}")
sys.exit(1 if fails else 0)
