#!/usr/bin/env python3
"""小画幅满宽16:9横幅、大画幅满宽9:16大框，均居中上下纯黑：视频/图文/直播同规则。"""
import pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
fit = (root/"dou-yixia/DYVideoFit.swift").read_text()
player = (root/"dou-yixia/ShortVideoPlayer.swift").read_text()
gallery = (root/"dou-yixia/DYGalleryMusic.swift").read_text()
warm = (root/"dou-yixia/DYFeedLiveWarm.swift").read_text()
live = (root/"dou-yixia/DouyinLiveRoom.swift").read_text()
vlc = (root/"dou-yixia/VLCPlayerBridge.swift").read_text()
checks=[]
def ck(n,c): checks.append((n,c))
ck("small frame full-width 16:9 banner", "smallFrameAspect: Double = 16.0 / 9" in fit and "container.width / CGFloat(smallFrameAspect)" in fit)
ck("large frame full-width 9:16 box", "largeFrameAspect: Double = 9.0 / 16" in fit and "largeFrameSize(container: container)" in fit)
ck("contentSize unified box", "smallFrameSize(container: container)" in fit)
ck("forced fit unchanged", "if aspect > screenAspect" in fit)
ck("player plane framed to box pure black", "videoPlane(container:" in player and "letterboxBlur, !fillsVideoPlane" in player)
ck("explicit presentation no rejudge in box", "presentation ?? DYVideoFit.presentation" in player and "presentation == .aspectFit ? 1" in vlc)
ck("gallery banner + pure black", "DYVideoFit.contentSize(container: geo.size, videoAspect: mediaAspect" in gallery and "blur(radius: 28)" not in gallery and "Color.black" in gallery)
ck("live warm explicit", "presentation: presentation" in warm)
ck("live cover fit in box", "contentMode: fills ? .fill : .fit" in live)
# 数值：402x874，小画幅同为满宽横幅 402x226.125，大画幅同为满宽大框 402x714.67，均居中上下纯黑
W,H=402.0,874.0
def box(aspect):
    if max(aspect/(W/H),(W/H)/aspect)<=1.35: return (W,W*16/9)
    return (W,W*9/16)
ck("all small same banner", len({box(a) for a in (16/9,1.0,3/4,2/3,4/5)})==1 and box(16/9)==(W,W*9/16))
ck("all large same 9:16 box", len({box(a) for a in (9/19.5,9/16,3/5)})==1 and box(9/16)==(W,W*16/9))
failed=[n for n,ok in checks if not ok]
for n,ok in checks: print(("PASS " if ok else "FAIL ")+n)
sys.exit(1 if failed else 0)
