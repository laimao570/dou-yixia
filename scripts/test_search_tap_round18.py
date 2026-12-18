#!/usr/bin/env python3
"""第十八轮追加：搜索圆钮点按修复静态回归（主页搜索/沉浸展开/消息扇形）。"""
import pathlib
ROOT = pathlib.Path(__file__).resolve().parents[1]
dock = (ROOT / 'DouDuo/DYNavigationDock.swift').read_text()
home = (ROOT / 'DouDuo/DDHomeLayouts.swift').read_text()
msgs = (ROOT / 'DouDuo/DouyinMessages.swift').read_text()
feed = (ROOT / 'DouDuo/DouyinFeedView.swift').read_text()

# 根因修复：轻点用真点按手势，不再靠 DragGesture(minimumDistance:0) 的 onChanged 记录
assert 'SpatialTapGesture(count: 1, coordinateSpace: .local)' in dock
assert 'hitsButton(value.location)' in dock
assert '@State private var touchStart' not in dock
# 短按即可拖动（第十八轮追加）：不用长按，位移过阈值进入拖动
assert 'DragGesture(minimumDistance: 8, coordinateSpace: .global)' in dock
assert 'LongPressGesture' not in dock
assert 'dragRejected' in dock  # 落点不在圆钮内整段不拖，展开区按钮不误拖
# 拖动不吞点按、松手不误触发：拖动全程压住 + 松手续压
assert 'guard !dragging, Date() > suppressTapUntil' in dock
assert 'suppressTapUntil = Date().addingTimeInterval(10)' in dock
assert 'suppressTapUntil = Date().addingTimeInterval(0.35)' in dock
# contentSize 未量到不误杀首点
assert 'guard contentSize.width > 0, contentSize.height > 0 else { return true }' in dock

# 一级主页：点圆钮打开搜索（卡片主页 + 经典底栏两处）
assert 'searchSession = DYSearchSession()' in home
assert 'onTap: {' in dock and 'onSearch()' in dock

# 视频沉浸：点圆钮展开/收起功能区（点赞/评论/收藏/搜索/全屏/更多）
assert 'onTap: toggleRail' in feed
for slot in ['douyin.like', 'douyin.comments', 'douyin.collect', 'douyin.search']:
    assert slot in feed, slot
assert 'DYRailSlot.fit' in feed  # 全屏/铺满
assert 'moreMenu(fg, inCapsule: true)' in feed  # 更多

# 消息页：点圆钮扇形展开五项
assert 'onTap: fanMainTap' in msgs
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
