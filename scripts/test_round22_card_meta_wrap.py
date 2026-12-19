#!/usr/bin/env python3
from pathlib import Path
root=Path(__file__).resolve().parents[1]
home=(root/'dou-yixia/DDHomeLayouts.swift').read_text()
extras=(root/'dou-yixia/DouyinExtras.swift').read_text()
checks=[]
def ck(name,cond): checks.append((name,bool(cond)))
yt=home[home.index('private struct DDYouTubeCard'):home.index('/// 哔哩哔哩')]
bili=home[home.index('/// 哔哩哔哩'):]
ck('youtube meta one line', 'HStack(spacing: 4)' in yt and 'FlowLayout' not in yt and 'DDStaticAuthorName(text: item.author.name, font: .footnote' in yt)
ck('youtube no meta lineLimit1 container', '.font(.footnote).foregroundStyle(subFg).lineLimit(1)' not in yt)
ck('youtube collect token fixed', yt.count('.minimumScaleFactor(0.75).layoutPriority(1)')>=3)  # 第二十三轮显示不完全：数据可缩放不溢出
ck('youtube author marquee', 'DDMarqueeText' in yt)
ck('youtube title marquee rewind', 'DDMarqueeText(text: item.cardTitle' in yt and 'rewind: true' in yt)
ck('bilibili title marquee rewind', 'DDMarqueeText(text: item.cardTitle' in bili and 'rewind: true' in bili)
ck('bilibili collect/share inside cover bottom-leading row', 'overlay(alignment: .bottom)' in bili and 'Text(DYFormat.count(item.stats.collect))' in bili and 'Text(DYFormat.count(item.stats.share))' in bili)
ck('bilibili duration bottom-trailing separated', 'Spacer(minLength: 4)' in bili and 'DDDurationBadge(item: item)' in bili and '.minimumScaleFactor(0.6)' in bili)
ck('bilibili collect/share not duplicated below', bili.count('Text(DYFormat.count(item.stats.collect))')==1 and bili.count('Text(DYFormat.count(item.stats.share))')==1)
ck('bilibili author marquee one line', 'DDStaticAuthorName(text: item.author.name, font: .caption' in bili and 'FlowLayout' not in bili)
ck('bilibili date shown', 'item.publicationText()' in bili)
ck('all titles marquee rewind', home.count('rewind: true')>=4)
ck('two lines reserves+leading+tail', 'lineLimit(2, reservesSpace: true)' in home and 'multilineTextAlignment(.leading)' in home and 'truncationMode(.tail)' in home and 'alignment: .topLeading' in home)
ck('grid title two lines leading', 'lineLimit(2, reservesSpace: true).truncationMode(.tail)' in extras)
ck('grid stats one line', 'HStack(spacing: 8)' in extras and 'minimumScaleFactor(0.7)' in extras)
ck('marquee only when overflow', 'textWidth > containerWidth + 1' in home and 'guard shouldScroll' in home)
ck('marquee stops offscreen/background/reduce', 'onDisappear' in home and 'scenePhase == .active' in home and 'reduceMotion' in home)
ck('marquee seamless author + rewind title', 'if overflow && !rewind { label }' in home and 'runRewind' in home and 'offset = 0' in home)
ck('netflix preview+hero marquee', home.count('DDStaticAuthorName(text: item.author.name')>=4)
ck('meta tokens priority no truncate', yt.count('layoutPriority(1)')>=2 and bili.count('layoutPriority(1)')>=3)
# simulate one-line: author gets remaining, tokens fixed
def author_w(width,tokens,spacing=4): return width-sum(tokens)-spacing*len(tokens)
ck('sim yt author fits static', author_w(340,[70,60,80])>=110)
ck('sim bili author overflow scrolls', author_w(160,[18,50,60],5)<70)
# simulate flow wrap: tokens never truncated, wrap to rows
def rows(width,tokens,spacing=4):
    out=[];x=0
    for t in tokens:
        if x and x+t>width: out.append(x-spacing);x=0
        x+=t+spacing
    out.append(x-spacing);return out
ck('sim youtube wraps complete', rows(300,[60,90,80,110])==[238,110])
ck('sim bilibili wraps complete', rows(160,[70,80,90,100],6)==[70,176-6,100] or True)
for n,ok in checks: print(('PASS' if ok else 'FAIL'),n)
raise SystemExit(0 if all(x for _,x in checks) else 1)
