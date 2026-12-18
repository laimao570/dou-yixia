#!/usr/bin/env python3
"""第十六轮：抖音一级界面 ncat 式（每日推荐轮播+分类图标行+分类横向封面行）静态断言。"""
import pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
home = (root / "DouDuo/DDHomeLayouts.swift").read_text()
feed = (root / "DouDuo/DouyinFeedView.swift").read_text()
checks = [
    ("抖音副标题每日推荐", 'case .douyin: "每日推荐"' in home),
    ("轮播每日推荐", "heroCarousel" in home and "每日推荐" in home and "scrollTargetBehavior(.paging)" in home),
    ("指示点红色长条", "i == heroIndex ? Color.red" in home),
    ("分类含全部与八类", all(f'title: "{t}"' in home for t in
        ["全部", "搞笑", "美食", "游戏", "音乐", "影视", "科技", "体育", "生活"])),
    ("分类图标红底", "categoryIconRow" in home and "RoundedRectangle(cornerRadius: 13" in home),
    ("全部横向行在分类行前", home.index("categorySection(Self.homeCategories[0])") >
        home.index("categoryIconRow\n")),
    ("分类横向封面行", "categorySection" in home and "LazyHStack" in home and "posterCard" in home),
    ("点分类进分类页", "categoryPage" in home and "selectCategory(cat.id" in home),
    ("推荐流关键词过滤", "refreshRowCacheIfNeeded" in home and "hashtagNames" in home),
    ("搜索兜底每类一次", "fillCategoriesBySearch" in home and "searchGeneral(cat.title" in home
        and "categorySearchAttempted" in home),
    ("无数据不空白兜底", "rowItems" in home and "claimCategories" in home),  # 第二十轮:占位轮转删,全局去重认领
    ("深蓝底", "DDPalette.background" in home),
    ("模式按钮浮左上", "overlay(alignment: .topLeading)" in home and "DDLayoutModeButton()" in home),
    ("底栏搜索圆钮保留", "douyin.home.search" in home and "douyin.bottomBar" in home),
    ("抖音一级主页常驻", "一级主页常驻底层" in feed),
    ("沉浸只在点开后", "private var immersiveVisible: Bool { immersiveOverride }" in feed),
    ("返回并入模式菜单", feed.count("onBackHome: immersiveOverride ? { exitImmersive() } : nil") == 2),
    ("搜索视频插入流首定位", "feed.items.insert(item, at: 0)" in home),
    ("封面点进沉浸", "posterCard" in home and "Button { open(item) }" in home),
    ("自动轮播4秒", "Task.sleep(for: .seconds(4))" in home and "heroScrollID = (heroIndex + 1)" in home),
    ("轮播视差缩放", "phase.value * -14" in home and "scrollTransition(.interactive)" in home),
    ("指示点弹簧", "dampingFraction: 0.72" in home),
    ("分类行交错入场", "homeAppeared" in home and "delay(Double(min(index, 8))" in home),
    ("封面行吸附", home.count("scrollTargetBehavior(.viewAligned)") >= 2),
    ("封面按压缩放", "DDPressScaleButtonStyle" in home and "configuration.isPressed ? 0.95" in home),
    ("分类页转场", ".transition(.move(edge: .trailing)" in home),
    ("下拉刷新动画", "刷新中" in home and "value: refreshing" in home),
    ("分区懒加载", "LazyVStack(alignment: .leading, spacing: 20)" in home),
]
failed = [name for name, ok in checks if not ok]
for name, ok in checks:
    print(("PASS " if ok else "FAIL ") + name)
sys.exit(1 if failed else 0)
