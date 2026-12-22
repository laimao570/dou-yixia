#!/usr/bin/env python3
"""双击视频顶部刷新回归：顶部带刷新拉新一批，其余位置双击仍点赞。"""
import pathlib
ROOT = pathlib.Path(__file__).resolve().parents[1]
gesture = (ROOT / 'dou-yixia/PlayerGestureView.swift').read_text()
player = (ROOT / 'dou-yixia/ShortVideoPlayer.swift').read_text()
feed = (ROOT / 'dou-yixia/DouyinFeedView.swift').read_text()
gallery = (ROOT / 'dou-yixia/DYGalleryMusic.swift').read_text()
compat = (ROOT / 'dou-yixia/DDCompatB.swift').read_text()

# 手势层把触点 y 与高度一起上报（以前只报 x/宽度，分不出顶部）
assert 'var onDoubleTap: (CGFloat, CGFloat, CGFloat, CGFloat) -> Void' in gesture
assert 'parent.onDoubleTap(loc.x, loc.y, v.bounds.width, v.bounds.height)' in gesture

# 播放器：顶部带（屏高 14%，72~120pt）走刷新，其余双击点赞；没传刷新回调时顶部也点赞
assert 'if let onDoubleTapTop, y <= min(max(height * 0.14, 72), 120)' in player
assert 'onDoubleTapTop()' in player and 'onDoubleTap?()' in player
assert 'var onDoubleTapTop: (() -> Void)? = nil' in player

# 推荐流两套界面都传刷新（当前条才接），走已选推荐的刷新路
assert 'onDoubleTapTop: active ? { tapChannel(.recommend, switchTab: selectTab) } : nil' in feed
assert 'onDoubleTapTop: active ? { tapChannel(.recommend) } : nil' in feed
# 三个视频页结构体都转发到播放器/图集
assert feed.count('onDoubleTapTop: onDoubleTapTop') == 6

# 图集同口径：顶部 110pt 内双击刷新，其余点赞
# iOS15：SpatialTapGesture(17+) 封装进 DDDoubleSingleTapModifier，17+ 保留落点、
# 15/16 降级 TapGesture 落点 nil（顶部刷新不触发、双击统一点赞，见注释口径）
assert 'DDDoubleSingleTapModifier(' in gallery
assert 'SpatialTapGesture(count: 2)' in compat and 'onDoubleTap(tap.location)' in compat
assert 'TapGesture(count: 2)' in compat and 'onDoubleTap(nil)' in compat
assert 'if let onDoubleTapTop, let point, point.y <= 110 { onDoubleTapTop() } else { onDoubleTap?() }' in gallery
print('double tap top refresh ok')
