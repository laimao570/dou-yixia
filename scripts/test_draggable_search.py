#!/usr/bin/env python3
"""第十四轮追加：悬浮搜索圆钮短按拖动的静态回归。"""
import pathlib
ROOT = pathlib.Path(__file__).resolve().parents[1]
dock = (ROOT / 'DouDuo/DYNavigationDock.swift').read_text()
home = (ROOT / 'DouDuo/DDHomeLayouts.swift').read_text()
msgs = (ROOT / 'DouDuo/DouyinMessages.swift').read_text()
feed = (ROOT / 'DouDuo/DouyinFeedView.swift').read_text()

# 共用修饰器（第十九轮 UIKit 三识别器）：短按位移过阈值拖动、长按二级菜单、放大+震动、松手持久化、钳制窗口内
assert 'struct DYDraggableSearchButton: ViewModifier' in dock
assert 'UIPanGestureRecognizer' in dock and 'hypot(t.x, t.y) > 8' in dock
assert 'UILongPressGestureRecognizer' in dock and 'press.minimumPressDuration = 0.45' in dock
assert 'scaleEffect(dragging ? 1.12 : 1' in dock
assert 'UIImpactFeedbackGenerator(style: .medium)' in dock
assert 'storedX = Double(final.width)' in dock and 'storedY = Double(final.height)' in dock
assert 'windowSize.width - r' in dock and 'windowSize.height - r' in dock  # 钳制不出屏
assert 'suppressTapUntil' in dock  # 拖动松手不误触发轻点
assert 'override func hitTest' in dock  # 落点只认圆钮范围，展开区穿透

# 三处位置分别记住
for key in ['messagesKey', 'homeKey', 'immersiveKey']:
    assert key in dock, key
assert dock.count('DYFloatingSearch.homeKey') >= 1
assert 'DYFloatingSearch.homeKey' in home
assert 'DYFloatingSearch.messagesKey' in msgs
assert 'DYFloatingSearch.immersiveKey' in feed

# 消息页：整簇拖动、轻点搜索、长按扇形展开、方向自适应镜像
assert 'onTap: fanMainTap' in msgs and 'onLongPress: fanMainLongPress' in msgs
assert 'fanExpandsLeft' in msgs and 'fanExpandsUp' in msgs
assert '(fanExpandsLeft ? 1 : -1)' in msgs and '(fanExpandsUp ? 1 : -1)' in msgs
assert 'douyin.messages.search.toggle' in msgs
# 扇形五项不互相遮挡：半径 156、180°~90° 每 22.5°，相邻圆心距 > 54pt 直径
import math
assert 'cos(rad) * 156' in msgs and 'sin(rad) * 156' in msgs
for a in ['angle: 180', 'angle: 157.5', 'angle: 135', 'angle: 112.5', 'angle: 90']:
    assert a in msgs, a
assert 2 * 156 * math.sin(math.radians(22.5 / 2)) > 54 + 6  # 留角标间隙
assert 'w * 0.5' in msgs  # 半屏为界镜像，183pt 外缘窄屏不出屏

# 沉浸页：整簇拖动、拖到上半屏胶囊朝下展开
assert 'railExpandsUp' in feed
assert 'if railExpanded, railExpandsUp { railCapsule(fg) }' in feed
assert 'if railExpanded, !railExpandsUp { railCapsule(fg) }' in feed
assert 'douyin.rail.searchToggle' in feed

# 主页两处（卡片主页 + 经典底栏）共用 home 位置、轻点仍开搜索
assert 'douyin.home.search' in home and 'douyin.home.search' in dock
print('draggable search ok')
