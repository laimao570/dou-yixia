#!/usr/bin/env python3
"""三布局卡片错位/标题重叠溢出/封面空白回归。

根源：未选中标题 Text.fixedSize(horizontal:true) 报告整行理想宽，
把卡片撑出列宽，封面随之移出屏幕、标题互相重叠。
"""
import pathlib
ROOT = pathlib.Path(__file__).resolve().parents[1]
home = (ROOT / 'dou-yixia/DDHomeLayouts.swift').read_text()

marquee = home[home.index('private struct DDMarqueeText'):home.index('private struct DDLayoutCover')]
inactive = marquee[marquee.index('if !active {'):marquee.index('} else {')]
assert 'fixedSize(horizontal: true' not in inactive, '未选中标题不得 fixedSize 撑宽卡片'
assert '.truncationMode(.tail)' in inactive
assert '.frame(maxWidth: .infinity, alignment: .leading)' in inactive
assert '.clipped()' in inactive

cover = home[home.index('private struct DDLayoutCover'):home.index('private struct DDLayoutAvatar')]
assert '.aspectRatio(aspect, contentMode: .fit)' in cover
assert '.frame(maxWidth: .infinity, maxHeight: .infinity)' in cover
assert cover.count('.clipped()') >= 2

for name in ('private struct DDYouTubeCard', 'private struct DDBilibiliCard'):
    card = home[home.index(name):]
    assert '.frame(maxWidth: .infinity, alignment: .leading)' in card
    assert '.clipped()' in card

thumb = home[home.index('private func thumbCell'):home.index('private func previewCard')]
assert '.frame(maxWidth: .infinity, alignment: .leading)' in thumb
assert '.clipped()' in thumb
print('card layout bounds ok')
