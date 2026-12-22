import pathlib
root=pathlib.Path(__file__).parent.parent
m=(root/'dou-yixia/DouyinMessages.swift').read_text(); c=(root/'dou-yixia/DYConversationCell.swift').read_text(); v=(root/'dou-yixia/DouyinFeedView.swift').read_text()
checks=[
 ('title20','size: 20, weight: .semibold' in m),('header52','.frame(height: 52)' in m),('friend50','width: 50, height: 50' in m),('cell56','compact ? 48 : 56' in c),('row76','height: 76' in c and 'senderLine.map' in c),('divider80','compact ? 8 : 80' in c),
 ('angles','fanAngles: [Double] = [90, 150, 210, 270]' in m and 'angles: [Double] = [90, 150, 210, 270]' in v),
 ('radius74','fanRadius: CGFloat = 74' in m and 'radius: CGFloat = 74' in v),
 ('order',m.index('fanCategory(.system')<m.index('fanCategory(.fans')<m.index('fanCategory(.interactive')<m.index('fanCategory(.stranger')),
 ('outer46','.frame(width: 46, height: 46)' in m),('center58','.frame(width: 58, height: 58)' in m),
 ('hold','holdDuration: 0.18, tapThroughScrub: true' in m),('autoCollapse','guard let hit else { collapseCategoryFan(); return }' in m),
 ('pull','fanPullTowardFinger' in m),('noSearchOuter','fanItem(title: "搜索"' not in m),
 ('centerAvatar58','ownAvatarURL' in m and 'Circle().stroke(.white.opacity(0.92), lineWidth: 1.5)' in m),('motionSame','response: 0.20, dampingFraction: 0.88' in m and 'response: 0.15, dampingFraction: 0.94' in m),('topInsetStatusOnly','messageTopInset: CGFloat { DYDuoMetrics.windowSafeTop }' in m),
 ('noMineFan','tab == .home, showsSearch' in pathlib.Path(root/'dou-yixia/DYNavigationDock.swift').read_text()),
 ('outerWhiteIcon','size: 19, weight: .semibold, design: .rounded' in m),
 ('noTintOuter','tint: .gray' not in m.split('floatingCategoryFan')[1].split('friendStrip')[0] and 'burstColor: tint' not in m),
 ('highlightSame','Circle().stroke(DDPalette.accent, lineWidth: 3)' in m and 'Circle().stroke(DDPalette.accent, lineWidth: 3)' in v),
]
for n,ok in checks: print(n,ok)
assert all(x for _,x in checks); print(f"{len(checks)}/{len(checks)}")
