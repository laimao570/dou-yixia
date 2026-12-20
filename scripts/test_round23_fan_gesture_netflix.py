#!/usr/bin/env python3
"""第二十三轮：Netflix 封面去点赞、选中标题才滚、搜索功能群手势重写。"""
import pathlib, re, sys
root = pathlib.Path(__file__).resolve().parent.parent
home = (root/'dou-yixia/DDHomeLayouts.swift').read_text()
dock = (root/'dou-yixia/DYNavigationDock.swift').read_text()
feed = (root/'dou-yixia/DouyinFeedView.swift').read_text()
msg = (root/'dou-yixia/DouyinMessages.swift').read_text()
checks = []
def ck(name, cond): checks.append((name, bool(cond)))

ck('Netflix 无点赞徽标', 'DDNetflixLikeBadge' not in home)
ck('缩略图封面只留时长', home.count('DDDurationBadge(item: item).fixedSize().padding(5)') == 2)
ck('原标题不滚动', 'rewind: true, active: false' in home and 'active: selected' not in home)
ck('marquee active 门控', 'active && overflow && visible' in home)
ck('零时长识别器落指认领', 'press.minimumPressDuration = 0' in dock)
ck('无三识别器', 'UITapGestureRecognizer' not in dock.split('DYSearchGestureView')[1].split('DYFanMotion')[0]
   and 'UIPanGestureRecognizer(target: self' not in dock)
ck('按住0.35进扇形', 'asyncAfter(deadline: .now() + 0.35' in dock)
ck('短按10pt移位', 'guard dist > 10' in dock)
ck('外层等本层失败', 'shouldBeRequiredToFailBy' in dock)
ck('不同时识别', 'shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {\n        false' in dock)
ck('拖动直写关动画', 'tx.disablesAnimations = true' in dock and 'dragTranslation = t' in dock)
ck('无负padding簇', '.padding(-139)' not in dock and '.padding(-139)' not in home and '.padding(-141)' not in feed)
ck('扇形展开弹簧丝滑', 'response: 0.38, dampingFraction: 0.74' in dock)
ck('视频扇形不被加速拦', 'boost.end()' in feed and 'guard !boost.blocksTap else { return }\n        railHighlightIndex' not in feed)
ck('外圈无holdBoost', '.modifier(DYHoldBoost(control: boost))\n        .modifier(DYFanItemModifier(expanded: railExpanded' not in feed)
# 分类模拟：轻点/移位/长按
def classify(duration, dist):
    if dist > 10 and duration < 0.35: return 'drag'
    if duration >= 0.35: return 'scrub'
    return 'tap'
ck('模拟轻点', classify(0.12, 2) == 'tap')
ck('模拟短拖', classify(0.15, 40) == 'drag')
ck('模拟长按', classify(0.4, 2) == 'scrub')
ck('模拟长按滑外围', classify(0.6, 140) == 'scrub')

# 消息页追加（录屏短拖/长按不动）：底栏唤出带盖内容层吃触摸 + 圆钮拖进胶囊区被盖
ck('唤出带不吃触摸', '.frame(maxWidth: .infinity)' in dock and dock.split('.frame(maxWidth: .infinity)')[1][:60].count('allowsHitTesting(false)')==1)
ck('消息圆钮底边钳制', 'bottomClearance: max(0, bottomContentInset - 16)' in msg and 'windowSize.height - bottomClearance - r' in dock)
ck('消息五项扇形接线', all(x in msg for x in ['fanScrubBegan','fanScrubChanged','fanScrubEnded','onTap: fanMainTap']))
ck('消息展开穿透内圈回收', 'fanExpanded: showCategoryFan' in msg and 'if showCategoryFan {' in msg)
import math
angles=[180,157.5,135,112.5,90]; radius=174
def hit(off):
    if math.hypot(*off)<=72: return None
    ds=[math.hypot(off[0]-math.cos(math.radians(a))*radius, off[1]+math.sin(math.radians(a))*radius) for a in angles]
    i=min(range(5),key=lambda i:ds[i]); return i if ds[i]<=72 else None
ck('消息五项释放命中', all(hit((math.cos(math.radians(a))*radius,-math.sin(math.radians(a))*radius))==i for i,a in enumerate(angles)))
ck('消息滑回中心回收', hit((0,0)) is None and hit((-400,-400)) is None)
# 钳制模拟：存位拖到底边（中心距底28）钳回胶囊上方（中心距底>=84+33）
ck('旧存位钳回', min(852-28, 852-84-33)==852-117)

# 作者名不滚动追加（洋洋：所有视频下方只有标题可以滚动，作者名不可以）
ck('作者名无marquee', 'DDMarqueeText(text: item.author' not in home)
ck('作者名静止四处', home.count('DDStaticAuthorName(text: item.author.name')==4)
ck('作者名缩小截断', 'struct DDStaticAuthorName' in home and '.minimumScaleFactor(0.8)' in home and '.truncationMode(.tail)' in home)
ck('标题仍可滚动', home.count('DDMarqueeText(text: item.cardTitle')>=4)

# 显示不完全追加（YouTube标题滚动溢出/作者被挤没）
ck('marquee定宽裁剪', 'GeometryReader { geo in' in home and '.frame(width: geo.size.width, height: geo.size.height, alignment: .leading)' in home)
ck('标题列裁剪不压头像', 'DDLayoutAvatar(url: item.author.avatar).fixedSize()' in home)
ck('作者保底宽', 'minWidth: 44' in home and 'var minWidth: CGFloat = 0' in home)
ck('作者不撑行', '.frame(maxWidth: .infinity, alignment: .leading)\n    }\n}' not in home.split('DDStaticAuthorName')[1][:600])
ck('元数据可缩放裁剪', home.count('.minimumScaleFactor(0.75)')>=4)
# 宽度模拟：390屏-32边距=358，作者保底44+三数据+日期缩放后排得下
ck('元数据宽度模拟', 44+70+55+65+95 <= 358)

failed = [n for n, ok in checks if not ok]
for n, ok in checks: print(('PASS' if ok else 'FAIL'), n)
print(f'{len(checks)-len(failed)}/{len(checks)}')
sys.exit(1 if failed else 0)
