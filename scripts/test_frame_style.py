#!/usr/bin/env python3
"""大/小画幅统一：大画面（9:16等）全屏铺满尺寸一致，小画面满宽完整居中；
设置里无画面样式选项；底部进度条已删，进度在右下悬浮菜单外圈彩虹环。"""
import pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
fit = (root / "dou-yixia/DYVideoFit.swift").read_text()
settings = (root / "dou-yixia/DYSettingsScreen.swift").read_text()
player = (root / "dou-yixia/ShortVideoPlayer.swift").read_text()
gallery = (root / "dou-yixia/DYGalleryMusic.swift").read_text()
live = (root / "dou-yixia/DouyinLiveRoom.swift").read_text()
checks = []
def ck(name, cond): checks.append((name, cond))

ck("auto large/small presentation",
   "fillWidth && isLargeFrame(videoAspect: videoAspect, screenAspect: screenAspect) ? .aspectFill : .aspectFit" in fit
   and "largeFrameMaxRatio: Double = 1.35" in fit)
ck("no frame style enum/picker in settings",
   "enum FrameStyle" not in fit and "settings.frameStyle" not in settings
   and 'title: "画面样式"' not in settings and "DYVideoFit.preferenceKey" not in settings)
ck("old forced-choice archive reset", '"douyin_autofit_v2"' in fit and '"douyin_autofit_v1"' not in fit)
ck("no bottom progress bar", "progressBar(" not in player
   and "DYVideoFit.progressTrackY(" not in player
   and "DDMenuProgress.shared.update(" in player)
ck("gallery follows size rule", "DYVideoFit.isLargeFrame(videoAspect: mediaAspect" in gallery
   and "scaledToFill()" in gallery and "scaledToFit()" in gallery)
ck("live cover follows size rule", "DYVideoFit.presentation(fillWidth: model.fillScreen, videoAspect: aspect" in live)

# 数值镜像：402x874 竖屏
W, H = 402.0, 874.0
SA = W / H
def is_large(aspect, screen=SA):
    return max(aspect / screen, screen / aspect) <= 1.35
def content(aspect, fill=True, w=W, h=H):
    if fill and is_large(aspect, w / h): return (w, h)
    if fill:  # 小画幅统一固定画框：竖屏 3:4 / 横屏 4:3
        box = 3/4 if w <= h else 4/3
        return (h * box, h) if w / h > box else (w, w / box)
    sa = w / h
    return (w, w / aspect) if aspect > sa else (h * aspect, h)

# 大画面统一全屏：9:19.5 与 9:16 都铺满，尺寸完全一致、不留上下色带
ck("9:19.5 fills", content(9/19.5) == (W, H))
ck("9:16 large fills unified", content(9/16) == (W, H))
ck("crop cap under 27pct", 1 - 1/1.35 < 0.27)
ck("3:4 small unified box", content(3/4) == (W, W * 4 / 3))
ck("1:1 small unified box", content(1.0) == (W, W * 4 / 3))
ck("16:9 small unified box", content(16/9) == (W, W * 4 / 3))
# 横屏窗口对称：19.5:9 与 16:9 大画面铺满，9:16 小画面满高居中
ck("landscape window 19.5:9 fills", content(19.5/9, w=H, h=W) == (H, W))
ck("landscape window 16:9 fills", content(16/9, w=H, h=W) == (H, W))
ck("landscape window 9:16 unified box", content(9/16, w=H, h=W) == (W * 4 / 3, W))
# 强制完整画面（评论小窗/捏合收拢）：大画面也完整显示
ck("force fit keeps whole frame", abs(content(9/16, fill=False)[1] - W * 16 / 9) < 0.01)
# 小画面真居中 + 介绍贴底
ck("true vertical center offset zero", "static func mediaCenterOffset(" in fit and "\n        0\n    }" in fit)
feed = (root / "dou-yixia/DouyinFeedView.swift").read_text()
ck("info pinned to bottom", "DYVideoFit.infoBottomPadding(safeBottom: insets.bottom, bottomBar: bottomBar)" in feed
   and "bottomBar > 0 ? bottomBar + 8 : max(safeBottom, 12) + 4" in fit)

failed = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(("PASS " if ok else "FAIL ") + n)
sys.exit(1 if failed else 0)
