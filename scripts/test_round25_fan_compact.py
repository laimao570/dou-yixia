#!/usr/bin/env python3
"""第二十五轮追加：扇形往回收一点（展开半径缩小，四处一致，命中同步）。"""
import math, pathlib, sys
root=pathlib.Path(__file__).resolve().parent.parent
dock=(root/"dou-yixia/DYNavigationDock.swift").read_text()
home=(root/"dou-yixia/DDHomeLayouts.swift").read_text()
feed=(root/"dou-yixia/DouyinFeedView.swift").read_text()
msgs=(root/"dou-yixia/DouyinMessages.swift").read_text()
fails=[]
def ck(n,c):
 print(("PASS " if c else "FAIL ")+n)
 if not c: fails.append(n)
ck("四项半径124三处", "channelFanRadius: CGFloat { 124 }" in dock and "homeFanRadius: CGFloat = 124" in home and "railFanRadius: CGFloat = 124" in feed)
ck("消息五项半径152", "fanRadius: CGFloat = 152" in msgs)
ck("无旧半径残留", all("142" not in x and "174" not in x for x in [dock,home,feed,msgs]))
ck("绘制命中同常量", all(s in x for s,x in [("radius: Self.channelFanRadius",dock),("radius: Self.homeFanRadius",home),("radius: Self.railFanRadius",feed),("radius: Self.fanRadius",msgs),("radius: fanRadius, inner: 64",msgs)]))
ck("四项命中阈值56", all(x.count("inner: 56, maxDistance: 56")==2 for x in [dock,home,feed]))
ck("滑出阈值同步", all("> 56 {" in x for x in [dock,home,feed]) and "> 64 { fanScrubMovedOut" in msgs)
# 几何模拟：相邻不重叠、与内圈不重叠
chord4=2*124*math.sin(math.radians(15)); chord5=2*152*math.sin(math.radians(11.25))
ck("四项相邻分开", chord4>56+6)
ck("五项相邻分开", chord5>54+4)
ck("外圈不压内圈", 124>31+28 and 152>29+27)
ck("收幅约13%", abs(124/142-0.873)<0.01 and abs(152/174-0.874)<0.01)
# 命中模拟（同 DYFanScrub 口径）
def hit(off,angles,R,inner,maxd):
 if math.hypot(*off)<=inner: return None
 ds=[math.hypot(off[0]-math.cos(math.radians(a))*R,off[1]+math.sin(math.radians(a))*R) for a in angles]
 i=min(range(len(ds)),key=lambda i:ds[i]); return i if ds[i]<=maxd else None
a4=[180,150,120,90]; a5=[180,157.5,135,112.5,90]
ck("四项圆心全命中", all(hit((math.cos(math.radians(a))*124,-math.sin(math.radians(a))*124),a4,124,56,56)==i for i,a in enumerate(a4)))
ck("五项圆心全命中", all(hit((math.cos(math.radians(a))*152,-math.sin(math.radians(a))*152),a5,152,64,64)==i for i,a in enumerate(a5)))
ck("中心不命中", hit((0,0),a4,124,56,56) is None and hit((0,0),a5,152,64,64) is None)
ck("空白不命中", hit((80,80),a4,124,56,56) is None)
print(f"\n{14-len(fails)}/14 passed" if not fails else f"\nFAILED {fails}")
sys.exit(1 if fails else 0)
