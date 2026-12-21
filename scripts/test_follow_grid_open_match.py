import pathlib, sys
home = pathlib.Path('dou-yixia/DDHomeLayouts.swift').read_text()
feed = pathlib.Path('dou-yixia/DouyinFeedView.swift').read_text()
checks = [
 ('pendingFollowItem' in home, 'whole-item handoff declared'),
 ('if channel == .follow { DDHomeLayout.pendingFollowItem = item }' in home, 'open() hands off follow item'),
 (feed.count('DDHomeLayout.pendingFollowItem') >= 4, 'both immersive handlers consume handoff'),
 (feed.count('m.items.insert(pending, at: 0)') == 2, 'missing item inserted at head in both'),
 ('pending.id == itemID' in feed, 'id verified before insert'),
]
for ok, name in checks: print(('PASS' if ok else 'FAIL'), name)
sys.exit(0 if all(o for o,_ in checks) else 1)
