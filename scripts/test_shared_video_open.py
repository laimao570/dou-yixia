import pathlib
r=pathlib.Path(__file__).parent.parent
feed=(r/'dou-yixia/DouyinFeedView.swift').read_text()
im=(r/'dou-yixia/DYNativeIM.swift').read_text()
more=(r/'dou-yixia/DouyinBridge+More.swift').read_text()
msg=(r/'dou-yixia/DouyinMessages.swift').read_text()
ex=(r/'dou-yixia/DouyinExtras.swift').read_text()
assert 'video_id=' in feed and 'play_addr.uri' in feed
assert 'rawID(content' in im
assert 'awemeDetailShared' in more and 'author-fallback' in more
assert 'awemeDetailShared' in msg
assert 'douyin.mine.upload' not in ex and 'douyin.author.publish' not in ex
print('ok')
