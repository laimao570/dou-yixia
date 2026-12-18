#!/usr/bin/env python3
"""第十七轮：主页/沉浸卡顿优化静态断言。"""
import pathlib
root = pathlib.Path(__file__).resolve().parent.parent
home = (root / "DouDuo/DDHomeLayouts.swift").read_text()
feed = (root / "DouDuo/DouyinFeedView.swift").read_text()
cache = (root / "DouDuo/CachedAsyncImage.swift").read_text()
checks = [
    ("分区懒加载", "LazyVStack(alignment: .leading, spacing: 20)" in home),
    ("分类结果缓存", "DDHomeRowCache" in home and "rowSignature" in home),
    ("haystack只拼一次", "let hays = feed.items.map" in home),
    ("搜索兜底延迟间隔", "Task.sleep(for: .seconds(1.5))" in home and ".milliseconds(400)" in home),
    ("hero降图828", "maxPixel: 828, aspect: 1.28" in home),
    ("poster降图420", "maxPixel: 420, aspect: 3 / 4" in home),
    ("预取同尺寸", "loadThumb(u, maxPixel: 828)" in home and "loadThumb(u, maxPixel: 420)" in home),
    ("封面行无逐卡scrollTransition", "scaleEffect(1 - abs(phase.value) * 0.05)" not in home),
    ("分区无spring入场", "phase.isIdentity ? 1 : 0.25" not in home),
    ("封面同步内存命中", "memoryHit" in home and "uiImage ?? memoryHit" in home),
    ("ncat不居中滚动", "layout != .douyin" in home),
    ("冻结equatable生效", feed.count(".equatable()") >= 2),
    ("退出全程冻结主页", "DDFrozenWhenCovered(covered: immersiveOverride)" in feed),
    ("主页不透明常驻", ".opacity(immersiveOverride && !immersiveExiting ? 0 : 1)" not in feed),
    ("根深蓝底防白闪", "DDPalette.background" in feed),
    ("缩略图解码并发上限", "thumbSlots = 4" in cache and "acquireThumbSlot" in cache),
    ("主页跟随系统浅深", "private var bg: Color { DDPalette.background }" in home),
    ("前景系统主次色", "private var fg: Color { DDPalette.textPrimary }" in home and "layout == .douyin ? .white" not in home),
    ("发现页深字", home.count("foregroundStyle(DDPalette.textPrimary)") >= 3),
    ("分类分区标题深字", "Text(cat.title).font(.footnote.weight(.medium)).foregroundStyle(fg)" in home),
    ("底栏玻璃带底色tint", home.count("tint(DDPalette.glassTint)") >= 2),
    ("根底色跟随系统", "DDPalette.background" in feed or "ddBackground" in feed),
]
failed = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(("PASS " if ok else "FAIL ") + n)
raise SystemExit(1 if failed else 0)
