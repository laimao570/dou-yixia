#!/usr/bin/env python3
"""第十九轮：更新内容进通知页 + 搜索圆钮三手势统一静态回归。"""
import pathlib
ROOT = pathlib.Path(__file__).resolve().parents[1]
dock = (ROOT / 'dou-yixia/DYNavigationDock.swift').read_text()
home = (ROOT / 'dou-yixia/DDHomeLayouts.swift').read_text()
msgs = (ROOT / 'dou-yixia/DouyinMessages.swift').read_text()
feed = (ROOT / 'dou-yixia/DouyinFeedView.swift').read_text()
notices = (ROOT / 'dou-yixia/ODNotices.swift').read_text()

# 1) 通知页内置历次更新：1.0.0–1.1.5 共 16 条，卡片标题+日期+条目，popup=false 不弹窗
assert 'enum DDUpdateNotices' in notices
for v in ['1.0.0','1.0.1','1.0.2','1.0.3','1.0.4','1.0.5','1.0.6','1.0.7','1.0.8','1.0.9',
          '1.1.0','1.1.1','1.1.2','1.1.3','1.1.4','1.1.5']:
    assert f'id: "update-{v}"' in notices, v
    assert f'title: "dou一下 {v} 更新"' in notices, v
assert notices.count('popup: false') >= 16
assert '本次更新：' in notices and '· ' in notices
# 第二十轮起断开远程源只留内置更新；首次标已读防红点风暴、后续新版自然未读
assert 'static func merged(remote: [ODNotice])' in notices
assert 'Self.merged(remote: [])' in notices and 'notices.json' not in notices
assert 'od_update_notices_seeded_v1' in notices
assert 'markRead(DDUpdateNotices.all.map(\\.id))' in notices
# 设置入口仍在
settings = (ROOT / 'dou-yixia/DYSettingsScreen.swift').read_text()
assert 'ODNoticesScreen(accent: accent)' in settings

# 2) 三手势统一：UIKit 三识别器同时识别手动分类，SwiftUI 手势不再抢占吞点按
assert 'DYSearchGestureOverlay' in dock and 'DYSearchGestureView' in dock
assert 'UITapGestureRecognizer' in dock
assert 'UIPanGestureRecognizer' in dock
assert 'UILongPressGestureRecognizer' in dock
assert 'press.minimumPressDuration = 0.45' in dock
assert 'SpatialTapGesture(count:' not in dock
assert 'DragGesture(minimumDistance: 0' not in dock
assert 'shouldRecognizeSimultaneouslyWith' in dock
# 落点只认圆钮范围，展开区按钮穿透
assert 'override func hitTest' in dock
assert 'diameter / 2 + 8' in dock
# 短按拖动过 8pt、长按/拖动压住轻点、松手续压
assert 'hypot(t.x, t.y) > 8' in dock
assert 'guard !dragging, !longPressed, Date() > suppressTapUntil' in dock
assert dock.count('suppressTapUntil = Date().addingTimeInterval(0.12)') >= 2

# 3) 逐界面：轻点任何界面=搜索，长按=本界面二级菜单
# 卡片主页：轻点搜索（长按分类菜单第二十一轮随分类删除）
assert 'searchSession = DYSearchSession()' in home
# 第二十一轮追加：分类全删，主页搜索圆钮长按分类菜单随之删除
assert 'showCategoryMenu' not in home
assert 'confirmationDialog("分类"' not in home
# 经典底栏：轻点搜索 / 长按频道菜单
# 第二十二轮追加：经典底栏频道菜单改扇形展开点选+拖动释放
assert 'onChannelFanSelect' in dock and 'channelFanCluster' in dock
assert 'onChannelFanSelect: { index in' in feed
assert 'confirmationDialog("频道"' not in feed  # 第二十二轮扇形替代弹窗
for ch in ['tapChannel(.recommend)', 'tapChannel(.follow)', 'tapChannel(.live)']:
    assert ch in feed, ch
# 视频沉浸：轻点搜索 / 长按展开功能区
assert 'onTap: railMainTap' in feed  # 第二十轮：展开点内圈回收，收起轻点搜索
assert 'onFanScrubBegan: railScrubBegan' in feed
# 消息页：轻点会话搜索 / 长按扇形五项
assert 'onTap: fanMainTap' in msgs and 'onFanScrubBegan: fanScrubBegan' in msgs
assert 'showMessageSearch = true' in msgs
assert 'showCategoryFan = true' in msgs
# 无障碍提示口径统一
for src in [dock, home, msgs, feed]:
    assert '长按可拖动到任意位置' not in src
print('round19 ok')
