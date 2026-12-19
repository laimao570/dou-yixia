#!/usr/bin/env python3
"""视频上下滑卡顿治理：邻页减负断言（静态检查，不编译）。"""
import pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
def read(p): return (root / p).read_text()
feed = read("dou-yixia/DouyinFeedView.swift")
theme = read("dou-yixia/Theme.swift")
title = read("dou-yixia/DouyinExpandableTitle.swift")
meta = read("dou-yixia/DYWorkMetadataText.swift")
dm = read("dou-yixia/DYDanmakuEngine.swift")
pre = read("dou-yixia/DYPreloader.swift")
checks = [
    ("彩虹环只挂当前页", "if isActive {\n                DYMenuRainbowRingReader()" in feed),
    ("邻页静态轨道圈", "Circle().stroke(.white.opacity(0.14), lineWidth: 3)" in feed),
    ("离屏停转彩虹", 'removeAnimation(forKey: "spin")' in feed),
    ("收起外圈轻量玻璃", ".ddMenuGlassCircle(light: !expanded)" in feed),
    ("轻量面跳过折射边", "if !light {" in theme and "var light: Bool = false" in theme),
    ("滑动中 hero 停阴影", "hero && !paging ? 0.14 : 0" in theme),
    ("触控板副本只 Duo 构造", feed.count("DYDuoMetrics.isDuoHardware && isCurrent") == 2),
    ("经典标题邻页不测截断", "guard active else { return }" in title and "active: isCurrent" in feed),
    ("展开标题邻页不测高", "if active {\n                        Text(cap)" in title),
    ("元数据邻页不发请求", "guard active, place == nil else { return }" in meta),
    ("弹幕滑动半帧率", "tickCount % 2 == 0" in dm and "DDScrollGate.shared.paging" in dm),
    ("预热等滑动停稳", "while DDScrollGate.shared.paging" in pre),
    ("关注状态只惊动当前页", "guard isCurrent else { return }" in feed),
    ("头像内存同步命中", "ImageCache.shared.memoryThumb(url, maxPixel: 144)" in feed),
]
bad = [n for n, ok in checks if not ok]
for n, ok in checks: print(("PASS " if ok else "FAIL ") + n)
print(f"{len(checks)-len(bad)}/{len(checks)}")
sys.exit(1 if bad else 0)
