import pathlib
root=pathlib.Path(__file__).parent.parent
m=(root/'dou-yixia/DouyinMessages.swift').read_text();d=(root/'dou-yixia/DYNavigationDock.swift').read_text();v=(root/'dou-yixia/DouyinFeedView.swift').read_text()
checks=[('avatar58','.frame(width: 58, height: 58)' in m and '.frame(width: 58, height: 58)' in v),('outer46radius74','width: 46, height: 46' in m and 'fanRadius: CGFloat = 74' in m),('ownAvatar','bridge.selfProfile()' in m and 'ownAvatarURL' in m),('searchTopRight','douyin.messages.search.toggle' in m.split('Telegram')[0]),('searchTransition','.scale(scale: 0.72, anchor: .trailing)' in m),('fastHold','holdDuration: 0.08' in m),('directScrub','tx.disablesAnimations = true; withTransaction(tx) { fanScrubOffset' in m),('drag6','guard dist > 6' in d),('scrub1','>= 1 else { return }' in d),('noPublish','发布作品' not in (root/'dou-yixia/DouyinExtras.swift').read_text())]
for n,o in checks: print(n,o)
assert all(o for _,o in checks)
