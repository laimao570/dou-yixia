#!/usr/bin/env python3
"""第二十一轮追加：Netflix 下方预览静音自动播放（洋洋：预览要动起来）。"""
import pathlib
root = pathlib.Path(__file__).resolve().parent.parent
home = (root / "dou-yixia/DDHomeLayouts.swift").read_text()
feed = (root / "dou-yixia/DouyinFeedView.swift").read_text()
checks = [
    ("预览播放器存在", "final class DDNetflixPreviewPlayer" in home
     and "AVQueuePlayer" in home and "AVPlayerLooper" in home),
    ("静音自动播放循环", home.count("player.isMuted = true") >= 3
     and "player.volume = 0" in home and "player.play()" in home),
    ("低码率优先保流畅", "[item.playSaver, item.play, item.playFast, item.playAlt]" in home
     and "preferredForwardBufferDuration = 4" in home),
    ("图文直播不建播放器", "guard item.live == nil else { return [] }" in home),
    ("只播选中一条", "selectedPreviewID" in home and "syncPreviewPlayback" in home
     and home.count("DDNetflixPreviewPlayer()") == 1),
    ("切选先停旧条", "stop()\n        currentID = item.id" in home),
    ("收起释放", "looper?.disableLooping()" in home and "player.removeAllItems()" in home
     and "if previewPlayer.currentID == item.id { previewPlayer.stop() }" in home),
    ("点选起播收起停播", ".onChange(of: selectedPreviewID) { _, _ in syncPreviewPlayback() }" in home),
    ("切tab频道后台停播", "previewActive" in home and "scenePhase == .active" in home
     and "mainTab == .home" in home and ".onChange(of: previewActive)" in home),
    ("沉浸盖住停揭开恢复", "homeCoveredNotification" in home and "homeRevealedNotification" in home
     and "homeCoveredNotification" in feed and "homeRevealedNotification" in feed),
    ("点预览先停再全屏", "previewPlayer.stop()\n            open(item)" in home
     and "点开全屏播放" in home),
    ("首帧就绪才淡入不闪黑", "isReadyForDisplay" in home and "markReady(id: item.id)" in home
     and "previewPlayer.ready && previewPlayer.currentID == item.id" in home),
    ("无静音预览徽标", 'Label("静音预览"' not in home and "speaker.slash.fill" not in home),
    ("滑回恢复滑走停", ".onAppear { syncPreviewPlayback() }" in home),
    ("CDN带头防403", "DYMedia.asset(candidates[candidateIndex])" in home),
]
failed = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(("PASS " if ok else "FAIL ") + n)
raise SystemExit(1 if failed else 0)
