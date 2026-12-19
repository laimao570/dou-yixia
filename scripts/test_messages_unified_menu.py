import pathlib
root=pathlib.Path(__file__).parent.parent
m=(root/'dou-yixia/DouyinMessages.swift').read_text(); c=(root/'dou-yixia/DYConversationCell.swift').read_text(); v=(root/'dou-yixia/DouyinFeedView.swift').read_text()
checks=[
 ('title32','size: 32, weight: .bold' in m),('friend64','width: 64, height: 64' in m),('cell64','compact ? 48 : 64' in c),
 ('angles','fanAngles: [Double] = [90, 150, 210, 270]' in m and 'angles: [Double] = [90, 150, 210, 270]' in v),
 ('radius74','fanRadius: CGFloat = 74' in m and 'radius: CGFloat = 74' in v),
 ('order',m.index('fanCategory(.system')<m.index('fanCategory(.fans')<m.index('fanCategory(.interactive')<m.index('fanCategory(.stranger')),
 ('outer46','.frame(width: 46, height: 46)' in m),('center58','.frame(width: 58, height: 58)' in m),
 ('hold','holdDuration: 0.22' in m),('autoCollapse','guard let hit else { collapseCategoryFan(); return }' in m),
 ('pull','fanPullTowardFinger' in m),('noSearchOuter','fanItem(title: "搜索"' not in m),
]
for n,ok in checks: print(n,ok)
assert all(x for _,x in checks); print(f"{len(checks)}/{len(checks)}")
