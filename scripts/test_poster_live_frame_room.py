import pathlib
home=pathlib.Path('dou-yixia/DDHomeLayouts.swift').read_text()
feed=pathlib.Path('dou-yixia/DouyinFeedView.swift').read_text()
checks=[
 ('poster no scrollTransition parallax','scrollTransition' not in home.split('heroCarousel')[1].split('bottomBar')[0]),
 ('poster meta current+next','withTaskGroup' in home and '[heroIndex, heroIndex + 1]' in home),
 ('poster dark placeholder','black.opacity(0.85)' in home),
 ('live capture VLC FLV','captureVLC' in home and 'saveVideoSnapshot' in home),
 ('live enter streams fallback','DYLiveEnterClient.streams(webRid: live.webRid)' in home),
 ('hls single 12s','timeoutSeconds: 12' in home),
 ('pending room handoff','pendingLiveRoom = live.room' in home),
 ('handlers open pending',feed.count('live.open(pending)')==2),
]
for n,ok in checks: print(('PASS' if ok else 'FAIL'),n)
assert all(o for _,o in checks)
print(f"{len(checks)}/{len(checks)}")
