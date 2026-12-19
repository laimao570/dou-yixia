#!/usr/bin/env python3
"""第十六轮：抖音一级界面 ncat 式（每日推荐轮播+分类图标行+分类横向封面行）静态断言。"""
import pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
home = (root / "dou-yixia/DDHomeLayouts.swift").read_text()
feed = (root / "dou-yixia/DouyinFeedView.swift").read_text()
checks = [
    ("抖音副标题每日推荐", 'case .douyin: "每日推荐"' in home),
    ("轮播每日推荐", "heroCarousel" in home and "每日推荐" in home and "scrollTargetBehavior(.paging)" in home),
    ("指示点红色长条", "i == heroIndex ? Color.red" in home),
    # 第二十一轮追加：分类图标行/分类行全删，仅全部缩略图+下方预览
    ("分类全删", "homeCategories" not in home and "categorySection" not in home),
    ("全部缩略图", "thumbRows" in home and 'Text("全部")' in home),
    ("下方预览", "previewCard(selected)" in home and "selectedPreviewID" in home),
    ("深蓝底", "DDPalette.background" in home),
    ("模式按钮浮左上", "overlay(alignment: .topLeading)" in home and "DDLayoutModeButton()" in home),
    ("底栏搜索圆钮保留", "douyin.home.search" in home and "douyin.bottomBar" in home),
    ("抖音一级主页常驻", "一级主页常驻底层" in feed),
    ("沉浸只在点开后", "private var immersiveVisible: Bool { immersiveOverride }" in feed),
    ("返回并入模式菜单", feed.count("onBackHome: immersiveOverride ? { exitImmersive() } : nil") == 2),
    ("封面点进沉浸", "Button { open(item) }" in home),
    ("自动轮播4秒", "Task.sleep(for: .seconds(4))" in home and "heroScrollID = (heroIndex + 1)" in home),
    ("轮播视差缩放", "phase.value * -14" in home and "scrollTransition(.interactive)" in home),
    ("指示点弹簧", "dampingFraction: 0.72" in home),
    ("封面按压缩放", "DDPressScaleButtonStyle" in home and "configuration.isPressed ? 0.95" in home),
    ("分区懒加载", "LazyVStack(alignment: .leading, spacing: 16)" in home),
]
failed = [name for name, ok in checks if not ok]
for name, ok in checks:
    print(("PASS " if ok else "FAIL ") + name)
sys.exit(1 if failed else 0)
