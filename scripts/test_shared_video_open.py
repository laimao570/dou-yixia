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
# 深挖轮：多路兜底 + 转义 ID + 网页路径同口径
assert 'multiDetailJS' in more and 'multi/aweme/detail' in more
assert 'resolveAuthorSec' in more and 'search-fallback' in more and 'author-fallback' in more
assert 'play_addr_h264' in feed and 'download_addr' in feed
assert 'NSRegularExpression' in im and '15...25' in im
assert msg.count('awemeDetailShared') >= 3 and 'via=web' in msg
print('deep ok')
