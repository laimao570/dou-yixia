#!/usr/bin/env python3
"""第十八轮追加：搜索圆钮点按修复静态回归（第十九轮手势统一后断言同步）。"""
import pathlib
ROOT = pathlib.Path(__file__).resolve().parents[1]
dock = (ROOT / 'DouDuo/DYNavigationDock.swift').read_text()
home = (ROOT / 'DouDuo/DDHomeLayouts.swift').read_text()
msgs = (ROOT / 'DouDuo/DouyinMessages.swift').read_text()
feed = (ROOT / 'DouDuo/DouyinFeedView.swift').read_text()

# 第十九轮根因修复：UIKit 三识别器（tap/pan/longPress）盖圆钮，SwiftUI 手势不再抢占
assert 'UITapGestureRecognizer' in dock and 'UIPanGestureRecognizer' in dock
assert 'UILongPressGestureRecognizer' in dock
assert 'SpatialTapGesture(count:' not in dock
assert 'shouldRecognizeSimultaneouslyWith' in dock
assert 'override func hitTest' in dock  # 落点不在圆钮内穿透，展开区按钮不误拖
# 短按拖动：位移过 8pt 进入拖动；长按 0.45 秒调二级菜单
assert 'hypot(t.x, t.y) > 8' in dock
assert 'press.minimumPressDuration = 0.45' in dock
# 拖动/长按不吞轻点、松手不误触发
assert 'guard !dragging, !longPressed, Date() > suppressTapUntil' in dock
assert 'suppressTapUntil = Date().addingTimeInterval(0.35)' in dock

# 一级主页：点圆钮打开搜索（卡片主页 + 经典底栏两处）
assert 'searchSession = DYSearchSession()' in home
assert 'onTap: {' in dock and 'onSearch()' in dock

# 视频沉浸（第十九轮）：轻点搜索、长按展开/收起功能区
assert 'onTap: { collapseRail(); onSearch() }' in feed
assert 'onLongPress: toggleRail' in feed
for slot in ['douyin.like', 'douyin.comments', 'douyin.collect', 'douyin.search']:
    assert slot in feed, slot
assert 'DYRailSlot.fit' in feed  # 全屏/铺满
assert 'moreMenu(fg, inCapsule: true)' in feed  # 更多

# 消息页（第十九轮）：轻点搜索、长按扇形展开五项
assert 'onTap: fanMainTap' in msgs and 'onLongPress: fanMainLongPress' in msgs
for title in ['"互动"', '"粉丝"', '"系统"', '"陌生人"', '"搜索"']:
    assert title in msgs, title
# 收藏量/转发量：官方 statistics.collect_count/share_count，拿不到隐藏不造假
extras = (ROOT / 'DouDuo/DouyinExtras.swift').read_text()
assert 'collect: st.collect_count || 0, share: st.share_count || 0' in feed
assert 'metaLine' in home and 'stats.collect > 0' in home and 'stats.share > 0' in home
assert '收藏"' not in home and '转发"' not in home  # 卡片收藏/转发只用符号不用文字
assert '次观看' not in home  # 卡片不再显示播放量位置
assert 'showsCollectShare' in extras and 'a.stats.collect > 0' in extras and 'a.stats.share > 0' in extras
assert 'douyin.grid.collectShareCount' in extras
# 自己主页：左上返回/右上双人钮删除，标题居中，齿轮保留
assert 'person.2.circle' not in extras.split('struct DYMineScreen')[1].split('private var settingsButton')[0]
assert 'placement: .principal' in extras
assert 'douyin.mine.settings' in extras
print('search tap round18 ok')
