#!/usr/bin/env python3
"""底栏 首页/消息/我的/布局；发现页删除，朋友/直播由顶部页签直达。"""
import pathlib
ROOT = pathlib.Path(__file__).resolve().parents[1]
dock = (ROOT / 'dou-yixia/DYNavigationDock.swift').read_text()
home = (ROOT / 'dou-yixia/DDHomeLayouts.swift').read_text()
feed = (ROOT / 'dou-yixia/DouyinFeedView.swift').read_text()

assert 'case home = "首页", messages = "消息", mine = "我的"' in dock
for src in (dock, home, feed):
    assert 'DYDiscoverScreen' not in src
    assert '.discover' not in src
    assert 'onDiscover' not in src
assert 'item("发现"' not in dock and 'bottomTab("发现"' not in home
assert 'Tab("发现"' not in feed

classic = dock[dock.index('struct DYClassicBottomBar<'):dock.index('struct DYActiveVideoActionsKey')]
order = [classic.index(f'item("{t}"') for t in ['首页', '消息', '我的']]
assert order == sorted(order), order
bar = home[home.index('private var bottomBar'):]
order = [bar.index(f'bottomTab("{t}"') for t in ['首页', '消息', '我的']]
assert order == sorted(order), order
assert '.frame(maxWidth: 288)' in dock and '.frame(maxWidth: 288)' in home  # 四项胶囊（布局进底栏）

assert 'selectChannel(.follow)' in home and 'selectChannel(.live)' in home
# 顶部统一页签替代旧频道返回标题栏；布局在我的后面
assert 'homeSectionTabs' in home and 'douyin.home.sections' in home
assert bar.index('bottomTab("我的"') < bar.index('DDLayoutModeButton(dock: true)')
assert classic.index('item("我的"') < classic.index('DDLayoutModeButton(dock: true)')
assert 'tapChannel(.follow)' in feed and 'tapChannel(.live)' in feed
print('no discover nav ok')
