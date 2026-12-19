#!/usr/bin/env python3
"""画面样式二选一：小画面居中（大画面强制缩小）/ 全屏大画面（小画面强制拉大），
不按横竖混排；底部进度条已删，进度改画右下悬浮菜单外圈彩虹环。"""
import pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
fit = (root / "dou-yixia/DYVideoFit.swift").read_text()
settings = (root / "dou-yixia/DYSettingsScreen.swift").read_text()
player = (root / "dou-yixia/ShortVideoPlayer.swift").read_text()
gallery = (root / "dou-yixia/DYGalleryMusic.swift").read_text()
live = (root / "dou-yixia/DouyinLiveRoom.swift").read_text()
checks = []
def ck(name, cond): checks.append((name, cond))

# 中央判定不看方向
ck("presentation ignores orientation",
   "fillWidth ? .aspectFill : .aspectFit" in fit
   and "fillWidth && sameOrientation" not in fit)
ck("frame style enum", "enum FrameStyle" in fit and '"小画面"' in fit and '"全屏"' in fit)
ck("settings picker", 'title: "画面样式"' in settings
   and "settings.frameStyle" in settings
   and "DYVideoFit.preferenceKey" in settings)
ck("no bottom progress bar", "progressBar(" not in player
   and "DYVideoFit.progressTrackY(" not in player
   and "DDMenuProgress.shared.update(" in player)
ck("gallery follows style", "fillWidth ? .resizeAspectFill" in gallery
   and "scaledToFill()" in gallery)
ck("live cover follows style", "let fills = model.fillScreen" in live
   and "room.portrait ==" not in live)

# 数值镜像：402x874 竖屏，topReserve=115 bottomReserve=230
W, H = 402.0, 874.0
def content(aspect, fill):
    if fill: return (W, H)
    return (W, W / aspect) if aspect > W / H else (H * aspect, H)
def offset(fitted_h):
    slack = H - fitted_h
    if slack <= 2: return 0.0
    return min(max((115 - 230) / 2, -slack / 2), slack / 2)
def frame_bottom(aspect, fill):
    _, fh = content(aspect, fill)
    return H / 2 + offset(fh) + fh / 2

# 横屏视频 16:9：小画面缩小居中（图一），全屏强制拉大铺满（裁两侧）
ck("landscape small shrinks", content(16/9, False) == (W, W * 9 / 16))
ck("landscape fullscreen fills", content(16/9, True) == (W, H))
# 竖屏视频 9:16：小画面完整居中，全屏铺满
ck("portrait small fits", abs(content(9/16, False)[1] - W * 16 / 9) < 0.01)
ck("portrait fullscreen fills", content(9/16, True) == (W, H))
# 进度条：小画面贴画幅下端 +7；全屏钳到 maxTrackY
max_track = H - 30
ck("frame bottom small",
   min(frame_bottom(16/9, False) + 7, max_track) == frame_bottom(16/9, False) + 7)
ck("frame bottom fullscreen",
   min(frame_bottom(16/9, True) + 7, max_track) == max_track)

failed = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(("PASS " if ok else "FAIL ") + n)
sys.exit(1 if failed else 0)
