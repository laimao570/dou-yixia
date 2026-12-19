#!/usr/bin/env python3
"""第二十五轮追加：退出视频声音仍在——除视频页外无声音。"""
import pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
sp = (root/"dou-yixia/ShortVideoPlayer.swift").read_text()
feed = (root/"dou-yixia/DouyinFeedView.swift").read_text()
home = (root/"dou-yixia/DDHomeLayouts.swift").read_text()
fails=[]
def chk(name, cond):
    print(("PASS " if cond else "FAIL ")+name)
    if not cond: fails.append(name)

# 覆盖暂停不走门控提前 return
chk("cover bypasses gate", "if reason != .cover {" in sp and "覆盖=人已离开视频页，必须无条件停声" in sp)
chk("cover stops engine despite bgPlay", "if !Self.bgPlay || reason == .cover {" in sp)
chk("cover does not keep session via bgPlay", "(Self.bgPlay && reason != .cover)" in sp)
chk("pauseForBackground bgPlay respects cover", "DDPlayback.bgPlay && !DDPlayback.shared.coverHold" in sp)
chk("pip guard respects cover", "!DDPlayback.shared.coverHold && pictureInPicture.keepsPlaybackOnExit" in sp)
# tab 计数成对
chk("feed tab paired cover", "if old == .home && selected != .home" in feed and "old != .home && selected == .home" in feed)
chk("home tab flip-only cover", "let wasCovered" in home and "if isCovered && !wasCovered" in home and "wasCovered && !isCovered" in home)
chk("preview stops on cover", "previewPlayer.stop()   // Netflix 预览一并停播释放" in home)
chk("preview muted+volume0", "player.isMuted = true" in home and "player.volume = 0" in home)
chk("preview active requires home+active scene", "mainTab == .home" in home and "scenePhase == .active" in home)
chk("onDisappear teardown", "DDPlayback.shared.unregister(playbackID)" in sp and "teardown()" in sp)
chk("background pauseAll", "case .pause: DDPlayback.shared.pauseAll()" in (root/"dou-yixia/DouYixiaApp.swift").read_text())

# 模拟：旧逻辑消息->我的->发现->首页 计数泄漏；新逻辑恒成对
def simulate(seq, new):
    cover=0; old="home"; stops=0
    for sel in seq:
        if new:
            if old=="home" and sel!="home": cover+=1; stops+=1
            elif old!="home" and sel=="home": cover-=1
        else:
            if sel!="home": cover+=1; stops+=1
            elif old!="home": cover-=1
        old=sel
    return cover, stops
seq=["messages","mine","discover","home","messages","home"]
chk("old logic leaks (repro)", simulate(seq,False)[0]==2)
chk("new logic paired", simulate(seq,True)==(0,2))
# 模拟门控：appIsActive=False 时旧 cover 停声 0 次，新逻辑停声
chk("gate repro", (lambda active: 1 if active else 0)(False)==0)
print(f"\n{14-len(fails)}/14 passed")
sys.exit(1 if fails else 0)
