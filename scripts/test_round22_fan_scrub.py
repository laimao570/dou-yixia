#!/usr/bin/env python3
"""第二十二轮追加：消息页跟手释放 + 展开态点内圈回收（消息/视频）。"""
import math, pathlib, re, sys
ROOT = pathlib.Path(__file__).resolve().parent.parent
dock = (ROOT/'DouDuo/DYNavigationDock.swift').read_text()
msg = (ROOT/'DouDuo/DouyinMessages.swift').read_text()
feed = (ROOT/'DouDuo/DouyinFeedView.swift').read_text()
fails=[]
def check(name, cond):
    print(('PASS ' if cond else 'FAIL ')+name)
    if not cond: fails.append(name)

# 手势层跟手通道
check('scrub callbacks in modifier', all(k in dock for k in
    ['onFanScrubBegan','onFanScrubChanged','onFanScrubEnded']))
check('long press enters scrub', 'scrubbing = true' in dock and 'onFanScrubBegan()' in dock)
check('scrub movement tracked', 'onFanScrubChanged?(scrubOffset)' in dock)
check('release triggers ended', 'onFanScrubEnded?(scrubOffset)' in dock)
check('allowableMovement relaxed while scrubbing',
      'g.allowableMovement = .greatestFiniteMagnitude' in dock)
check('short drag move preserved', 'hypot(t.x, t.y) > 8' in dock and 'onDragBegan()' in dock)
check('light tap preserved', 'handleTap' in dock and 'onTap()' in dock)
check('dragging blocks long press (move wins)', 'guard !dragging else { return }' in dock)

# 展开态点内圈回收
check('expanded hitTest passthrough', 'if fanExpanded { return nil }' in dock)
check('messages passes fanExpanded', 'fanExpanded: showCategoryFan' in msg)
check('video passes fanExpanded', 'fanExpanded: railExpanded' in feed)
check('messages inner tap', '.onTapGesture { fanMainTap() }' in msg)
check('video inner tap', '.onTapGesture { railMainTap() }' in feed)
check('messages expanded tap collapses',
      re.search(r'func fanMainTap\(\) \{\s*if showCategoryFan \{\s*collapseCategoryFan\(\)', msg) is not None)
check('video expanded tap collapses',
      re.search(r'func railMainTap\(\) \{\s*if railExpanded \{\s*collapseRail\(\)', feed) is not None)

# 消息页滑选逻辑
check('fan angles/radius', 'fanAngles: [Double] = [180, 157.5, 135, 112.5, 90]' in msg
      and 'fanRadius: CGFloat = 174' in msg)
check('highlight state', 'fanHighlightIndex' in msg and 'UISelectionFeedbackGenerator' in msg)
check('highlight visual scale+stroke',
      'highlighted: fanHighlightIndex == index' in msg and 'highlighted ? 1.22 : 1' in dock
      and 'lineWidth: 3' in msg)
check('release routes', all(k in msg for k in
    ['case 0: selectCategory(.interactive)','case 1: selectCategory(.fans)',
     'case 2: selectCategory(.system)','case 3: selectCategory(.stranger)',
     'case 4: openMessageSearch()']))
check('center/blank release only collapses', 'fanScrubMovedOut' in msg and '保持展开' in msg)
check('wired scrub callbacks', all(k in msg for k in
    ['onFanScrubBegan: fanScrubBegan','onFanScrubChanged: fanScrubChanged',
     'onFanScrubEnded: fanScrubEnded']))

# 命中模拟（与 fanHitIndex 同口径）
angles=[180,157.5,135,112.5,90]; R=174
def hit(x,y):
    if math.hypot(x,y)<=72: return None
    ds=[(math.hypot(x-math.cos(math.radians(a))*R, y+math.sin(math.radians(a))*R),i)
        for i,a in enumerate(angles)]
    d,i=min(ds)
    return i if d<=72 else None
for i,a in enumerate(angles):
    check(f'item {i} center hits', hit(math.cos(math.radians(a))*R,-math.sin(math.radians(a))*R)==i)
check('center no hit', hit(0,0) is None and hit(-30,-30) is None)
check('blank far no hit', hit(200,200) is None and hit(-400,-400) is None)
check('between items nearest', hit(math.cos(math.radians(146))*R,-math.sin(math.radians(146))*R) in (1,2))

print(f"\n{len(fails)} failures")
sys.exit(1 if fails else 0)
