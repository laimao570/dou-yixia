#!/usr/bin/env python3
"""第二十二轮追加：消息页外围点击无效 + 点开无显示/显示不全/无封面/文案重复修复。
不新增按钮：只修现有五项命中与内容。"""
import pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
msgs = (root/'dou-yixia/DouyinMessages.swift').read_text()
bridge = (root/'dou-yixia/DouyinBridge+More.swift').read_text()
fan = msgs[msgs.index('private var floatingCategoryFan'):msgs.index('private func collapseCategoryFan')]
checks = []
def ck(name, cond): checks.append((name, bool(cond)))
# 外围点击：408 簇全屏 position 定位，不再负 padding 把外圈挤出父级命中范围
ck('fan geometry position', 'GeometryReader { geo in' in fan and '.position(x: geo.size.width - 43' in fan)
ck('fan no negative padding', '.padding(-175)' not in fan)
ck('fan cluster 408', '.frame(width: 408, height: 408)' in fan)
for title in ['互动','粉丝','系统','陌生人','搜索']:
    ck(f'fan item {title}', f'title: "{title}"' in fan)
ck('fan items select routes', all(x in fan for x in ['.interactive','.fans','.system','.stranger','openMessageSearch()']))
ck('no new button in fan', fan.count('fanCategory(') == 4 and fan.count('fanItem(') == 1)
# 文案去重
ck('displayText dedupe', 'var displayText' in bridge and 'd == a' in bridge and 'a.contains(d)' in bridge and 'd.contains(a)' in bridge)
ck('row uses displayText', 'emojiStore.rich(n.displayText)' in msgs)
def disp(a,d):
    a,d=a.strip(),d.strip()
    if not d or d==a or d in a: return a
    if a in d: return d
    return f'{a} · {d}'
ck('sim duplicate once', disp('赞了你推荐的作品','赞了你推荐的作品')=='赞了你推荐的作品')
ck('sim distinct kept', disp('赞了你的作品','好看')=='赞了你的作品 · 好看')
# 封面/awemeID 兜底
ck('cover fallback layers', 'coverListOf(n.aweme)' in bridge and 'coverListOf(gn.aweme)' in bridge)
ck('awemeID fallback', 'inn.aweme_id' in bridge and 'aweme_id=(\\d+)' in bridge)
ck('cover resolver detail', 'DYNoticeCoverResolver' in msgs and 'awemeDetail' in msgs)
# 点开无显示：过滤空但有下一页自动续拉
ck('empty visible auto load', 'visibleItems.isEmpty && hasMore' in msgs and 'reload(reset: false)' in msgs)
ck('empty state kept', '暂无消息' in msgs)
ck('stranger empty state', '暂无陌生人消息' in msgs)
fails=[n for n,ok in checks if not ok]
for n,ok in checks: print(('PASS ' if ok else 'FAIL ')+n)
print(f'{len(checks)-len(fails)}/{len(checks)}')
sys.exit(1 if fails else 0)
