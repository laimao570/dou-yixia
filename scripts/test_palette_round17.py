#!/usr/bin/env python3
"""第十七轮追加：颜色统一——全 App 一套色板，浅全浅、深全深，跟随系统不混搭。"""
import pathlib, re, sys
ROOT = pathlib.Path(__file__).resolve().parent.parent
fails = []
def check(name, cond):
    print(('PASS' if cond else 'FAIL'), name)
    if not cond: fails.append(name)

theme = (ROOT/'dou-yixia/Theme.swift').read_text()
for token in ['enum DDPalette','static let background','static let card','static let elevated',
              'static let textPrimary','static let textSecondary','static let separator',
              'static let accent','static let glassTint','static let onMedia','static let mediaScrim']:
    check(f'色板含 {token}', token in theme)

appear = (ROOT/'dou-yixia/DDAppearance.swift').read_text()
check('旧别名全部指向色板', appear.count('DDPalette.') >= 7 and 'Color("AppBackground")' not in appear)

allswift = {p.name: p.read_text() for p in (ROOT/'dou-yixia').glob('*.swift')}
joined = '\n'.join(allswift.values())
check('无强制深色 environment', 'environment(\\.colorScheme, .dark)' not in joined)
check('无强制深色 preferred', 'preferredColorScheme(.dark)' not in joined)
check('无白字写死前景', not re.search(r'foreground(?:Style|Color)\(\.white', joined))
check('无 primary/secondary 写死前景', not re.search(r'foreground(?:Style|Color)\((?:Color\.)?\.(primary|secondary)\b', joined))
check('无系统灰底写死', 'secondarySystemBackground' not in joined and 'systemGroupedBackground' not in joined)
check('强调红只在色板定义', joined.count('green: 0.17, blue: 0.33') <= 2)
home = allswift['DDHomeLayouts.swift']
check('三排列同一底色', 'private var bg: Color { DDPalette.background }' in home)
check('底栏玻璃 tint 统一', 'ddLiquidGlassCapsule()' in allswift['DYNavigationDock.swift'] and 'tint: Color? = DDPalette.glassTint' in allswift['Theme.swift'])
check('色板被广泛套用', joined.count('DDPalette.') > 250)
sys.exit(1 if fails else 0)
