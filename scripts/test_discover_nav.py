#!/usr/bin/env python3
"""第十四轮追加：底栏 首页/消息/发现/我的 + 顶栏只留模式按钮 + 朋友/直播并入发现。"""
import pathlib
ROOT = pathlib.Path(__file__).resolve().parents[1]
dock = (ROOT / 'dou-yixia/DYNavigationDock.swift').read_text()
home = (ROOT / 'dou-yixia/DDHomeLayouts.swift').read_text()
feed = (ROOT / 'dou-yixia/DouyinFeedView.swift').read_text()

# 主 tab 新增发现，顺序 首页/消息/发现/我的
assert 'case home = "首页", messages = "消息", discover = "发现", mine = "我的"' in dock

# 经典底栏顺序与发现高亮（朋友/直播内容里发现高亮）
classic = dock[dock.index('struct DYClassicBottomBar<'):dock.index('struct DYActiveVideoActionsKey')]
order = [classic.index(f'item("{t}"') for t in ['首页', '消息', '发现', '我的']]
assert order == sorted(order), order
assert 'item("朋友"' not in classic
assert 'discoverSelected' in classic and 'onDiscover()' in classic
assert 'DYDraggableSearchButton' in classic  # 搜索圆钮保留可拖动

# 卡片主页底栏同顺序
bar = home[home.index('private var bottomBar'):]
order = [bar.index(f'bottomTab("{t}"') for t in ['首页', '消息', '发现', '我的']]
assert order == sorted(order), order
assert 'bottomTab("朋友"' not in home

# 顶栏只留左上角模式按钮：卡片/经典/上游三处都不再有推荐/直播页签行
assert 'channelTab' not in home
assert 'topBarRow' not in feed
assert feed.count('顶栏除左上角界面模式按钮不动，其他全部去掉') >= 2
assert 'headerSearch' not in feed  # 经典顶栏右上角搜索去掉，走底栏搜索圆钮

# 发现页组件：微信排列两行 朋友/直播（无障碍标签随行标题）
assert 'struct DYDiscoverScreen: View' in home
assert 'row("朋友"' in home and 'row("直播"' in home
assert 'row("朋友流"' not in home and 'row("直播流"' not in home
assert '.accessibilityLabel(title)' in home  # 无障碍标签同步行标题
assert 'douyin.discover.friends' in home and 'douyin.discover.live' in home
assert 'DDPalette.background' in home and 'chevron.right' in home

# 三种模式接线：卡片主页发现详情、经典发现 tab、上游模块菜单发现
assert 'discoverDetail' in home and 'openDiscover(.follow)' in home and 'openDiscover(.live)' in home
assert 'Tab("发现", systemImage: "safari", value: DYMainTab.discover)' in feed
assert 'douyin.module.item.discover' in feed and 'showDiscover = true' in feed

# 主页默认为推荐
assert '主页默认为推荐' in home and '主页默认为推荐' in feed
assert 'if channel != .recommend { channel = .recommend' in home
print('discover nav ok')
