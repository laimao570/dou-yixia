#!/usr/bin/env python3
"""下拉刷新无反应回归：偏移兜底、全频道反馈、短内容回弹。"""
import pathlib
ROOT = pathlib.Path(__file__).resolve().parents[1]
home = (ROOT / 'dou-yixia/DDHomeLayouts.swift').read_text()
assert 'pullArmed' in home
assert 'onScrollGeometryChange' in home and 'offset < -72' in home
assert home.count('scrollBounceBehavior(.always, axes: .vertical)') >= 2
assert home.count('await Task { await refresh() }.value') == 2
ref = home[home.index('private func refresh() async'):home.index('/// 朋友页补拉')]
assert 'guard !refreshing else { return }' in ref
assert ref.count('已刷新') >= 3
assert '离线播放中，联网后可刷新' in ref
# 海报/直播抓帧/串房未推送改动保留
assert 'pendingLiveRoom' in home
print('pull refresh fallback ok')
