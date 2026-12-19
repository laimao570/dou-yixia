#!/usr/bin/env python3
"""底栏只剩 首页/消息/我的；发现页删除，朋友/直播由搜索扇形直达。"""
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
assert '.frame(maxWidth: 216)' in dock and '.frame(maxWidth: 216)' in home

assert 'selectChannel(.follow)' in home and 'selectChannel(.live)' in home
assert 'channelHeader' in home and 'douyin.channel.back' in home
assert 'tapChannel(.follow)' in feed and 'tapChannel(.live)' in feed
print('no discover nav ok')
