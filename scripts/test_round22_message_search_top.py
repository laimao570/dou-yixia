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
ck('glass capsule + focus + clear + close', all(x in s for x in ['.ddSystemGlassStatic(in: .capsule)','.focused($messageSearchFocused)','清除搜索','关闭搜索','closeMessageSearch()']))
ck('title not squeezed', '.fixedSize()' in header)
control = s[s.index('private var messageSearchControl'):s.index('private func openMessageSearch')]
ck('single morph no ghost', control.count('magnifyingglass') == 1 and control.count('ddSystemGlassStatic') == 1 and 'scale(scale:' not in control and '.transition(.opacity)' in control)
ck('open/close + debounce kept', all(x in s for x in ['openMessageSearch()','messageSearchFocused = true','milliseconds(180)']))
for name,ok in checks: print(('PASS' if ok else 'FAIL'),name)
sys.exit(0 if all(o for _,o in checks) else 1)
