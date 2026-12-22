#!/usr/bin/env python3
"""第二十二轮追加：消息页搜索框移到最上方「消息」标题旁边同行。"""
import pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
s = (root/'dou-yixia/DouyinMessages.swift').read_text()
checks=[]
def ck(name,cond): checks.append((name,bool(cond)))
header = s[s.index('private var root: some View'):s.index('Telegram 式常驻圆角搜索栏')]
fan = s[s.index('private var floatingCategoryFan'):s.index('private func collapseCategoryFan')]
ck('search field beside title in header', 'Text("消息")' in header and 'messageSearchControl' in header and header.index('Text("消息")') < header.index('messageSearchControl'))
ck('only when floating search open', 'if floatingCategories' in header and 'douyin.messages.search.toggle' in s)
ck('no floating search in list overlay', '搜索会话' not in fan and 'showMessageSearch {' not in fan)
ck('single search field definition', s.count('TextField("搜索会话"') == 1)
ck('solid capsule + focus + clear + close', all(x in s for x in ['Capsule().fill(DDPalette.card)','.focused($messageSearchFocused)','清除搜索','关闭搜索','closeMessageSearch()']))
ck('title not squeezed', '.fixedSize()' in header)
control = s[s.index('private var messageSearchControl'):s.index('private func openMessageSearch')]
ck('no ghost: no glass/crossfade/scale in control', 'ddSystemGlassStatic' not in control and 'glassEffect' not in control and '.transition(.opacity)' not in control and 'scaleEffect' not in control and 'matchedGeometry' not in control)
ck('no ghost: instant identity branches', control.count('.transition(.identity)') == 2 and 'if showMessageSearch {' in control)
ck('no ghost: opaque fill single stroke', control.count('DDPalette.card') == 2 and control.count('glassStroke, lineWidth: 1') == 2)
ck('no ghost: open/close disables animations', s.count('tx.disablesAnimations = true') >= 2 and 'withAnimation(.spring(response: 0.28' not in s and 'withAnimation(.spring(response: 0.24' not in s)
ck('no ghost: title instant hide + header animation nil', 'if !showMessageSearch {' in header and '.animation(nil, value: showMessageSearch)' in s)
ck('no ghost: no ancestor animation on search state', '.animation(.spring(response: 0.34, dampingFraction: 0.78), value: showMessageSearch)' not in s)
ck('open/close + debounce kept', all(x in s for x in ['openMessageSearch()','messageSearchFocused = true','milliseconds(180)']))
for name,ok in checks: print(('PASS' if ok else 'FAIL'),name)
sys.exit(0 if all(o for _,o in checks) else 1)
