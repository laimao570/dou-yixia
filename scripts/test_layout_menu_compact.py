#!/usr/bin/env python3
"""左上角界面模式菜单紧凑化：宽148/行高42/小字号，逻辑不变。"""
import pathlib, sys
s = pathlib.Path(__file__).resolve().parent.parent.joinpath('dou-yixia/DDHomeLayouts.swift').read_text()
menu = s[s.index('private var menu'):s.index('/// 频道')]
checks = [
    ('菜单宽148', '.frame(width: 148)' in menu),
    ('无旧宽300', 'width: 300' not in menu),
    ('行高42', menu.count('.frame(height: 42)') == 2),
    ('无旧行高54', 'height: 54' not in menu),
    ('标题footnote', '.font(.footnote.weight(.semibold))' in menu),
    ('行字subheadline', menu.count('font(.subheadline') == 2),
    ('图标16', menu.count('size: 16') == 2),
    ('点选逻辑保留', 'raw = m.rawValue' in menu and 'open = false' in menu),
    ('打勾保留', '"checkmark"' in menu),
    ('文字不截断', menu.count('fixedSize(horizontal: true') == 2),
    ('返回保留', 'douyin.layout.backHome' in menu),
    ('三布局图标单色描边', 'current.accent' not in s and 'm.accent' not in menu and '"play.rectangle"' in s and '"rectangle.grid.2x2"' in s and '"play.rectangle.on.rectangle"' in s),
    ('菜单打开 守住胶囊', 'DYBottomBarReveal.shared.hold()' in s and 'releaseHold()' in s),
    ('选完一起退场', 'DYBottomBarReveal.shared.hide()' in menu),
]
for name, ok in checks:
    print(('PASS' if ok else 'FAIL'), name)
sys.exit(0 if all(ok for _, ok in checks) else 1)
