#!/usr/bin/env python3
"""第二十二轮追加：所有右下悬浮按钮统一拖动释放（视频/消息/主页/经典底栏）。

原展开点击保留（长按展开、没滑出内圈松手保持展开点选、点内圈回收），
另加按住拖到外围松开释放触发；拖动高亮放大回弹+震动，释放扩散环特效。
"""
import math, pathlib, sys
ROOT = pathlib.Path(__file__).resolve().parent.parent
dock = (ROOT/'DouDuo/DYNavigationDock.swift').read_text()
msg = (ROOT/'DouDuo/DouyinMessages.swift').read_text()
feed = (ROOT/'DouDuo/DouyinFeedView.swift').read_text()
home = (ROOT/'DouDuo/DDHomeLayouts.swift').read_text()
fails=[]
def check(name, cond):
    print(('PASS ' if cond else 'FAIL ')+name)
    if not cond: fails.append(name)

# 共用几何 + 特效
check('shared hit geometry', 'enum DYFanScrub' in dock and 'static func hitIndex' in dock)
check('highlight scale in modifier', 'highlighted ? 1.22 : 1' in dock)
check('burst ring effect', 'burstToken' in dock and 'burstScale = 2.1' in dock and 'burstOpacity = 0' in dock)
check('scrub inner ring + scale', 'scrubbingVisual' in dock and 'dragging || scrubbingVisual ? 1.12 : 1' in dock)
check('selection haptic all surfaces',
      all('UISelectionFeedbackGenerator' in s for s in (dock, msg, feed, home)))
check('release success haptic all surfaces',
      all('UINotificationFeedbackGenerator' in s for s in (dock, msg, feed, home)))

# 四处接线：展开点击 + 拖动释放
for name, src, keys in [
    ('messages', msg, ['onFanScrubBegan: fanScrubBegan','onFanScrubEnded: fanScrubEnded',
                       'fanBurstToken','fanScrubMovedOut']),
    ('video', feed, ['onFanScrubBegan: railScrubBegan','onFanScrubEnded: railScrubEnded',
                     'railBurstToken','railScrubMovedOut','case 0: onLike()','case 2:']),
    ('home', home, ['onFanScrubBegan: homeFanScrubBegan','onFanScrubEnded: homeFanScrubEnded',
                    'homeFanBurstToken','homeFanMovedOut','homeFanItem(title: "推荐"',
                    'homeFanItem(title: "直播"']),
    ('classic', dock, ['onFanScrubBegan: channelFanScrubBegan','onFanScrubEnded: channelFanScrubEnded',
                       'channelFanBurstToken','channelFanMovedOut','channelFanItem(title: "朋友"',
                       'onChannelFanSelect']),
]:
    check(f'{name} scrub wired', all(k in src for k in keys))
    check(f'{name} stay expanded for click', 'MovedOut' in src and '保持展开' in src)

check('classic channel select routed', 'onChannelFanSelect: { index in' in feed
      and 'tapChannel(.follow)' in feed and 'tapChannel(.live)' in feed)
check('old channel dialog removed', 'showChannelMenu' not in feed and 'onSearchLongPress' not in dock+feed)
check('inner tap collapse all', all(k in dock+msg+feed+home for k in
      ['channelFanMainTap','homeFanMainTap','fanMainTap','railMainTap']))
check('light tap search preserved', 'handleTap' in dock and 'onTap()' in dock)
check('short drag move preserved', 'hypot(t.x, t.y) > 8' in dock)

# 四项扇形命中模拟（视频/主页/经典同口径 angles 180/150/120/90 r142 inner64 max64）
angles=[180,150,120,90]; R=142
def hit(x,y):
    if math.hypot(x,y)<=64: return None
    ds=[(math.hypot(x-math.cos(math.radians(a))*R, y+math.sin(math.radians(a))*R),i)
        for i,a in enumerate(angles)]
    d,i=min(ds)
    return i if d<=64 else None
for i,a in enumerate(angles):
    check(f'fan4 item {i} hits', hit(math.cos(math.radians(a))*R,-math.sin(math.radians(a))*R)==i)
check('fan4 center no hit (stay expanded)', hit(0,0) is None and hit(-40,-40) is None)
check('fan4 blank no hit (collapse)', hit(200,200) is None)

print(f"\n{len(fails)} failures")
sys.exit(1 if fails else 0)
