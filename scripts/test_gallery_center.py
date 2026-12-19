#!/usr/bin/env python3
"""第十四轮追加断言：所有沉浸内容（视频/图文/直播）统一垂直居中于可用区，不偏下。"""
import pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
def read(p): return (root / p).read_text()
checks = []
def ck(name, cond): checks.append((name, cond))

fit = read("dou-yixia/DYVideoFit.swift")
ck("shared reserves", "static func mediaTopReserve(safeTop: CGFloat) -> CGFloat { safeTop + 56 }" in fit
   and "static func mediaBottomReserve(safeBottom: CGFloat) -> CGFloat { max(safeBottom, 18) + 196 }" in fit)
ck("shared center offset clamped", "static func mediaCenterOffset(" in fit
   and "return min(max((topReserve - bottomReserve) / 2, -slack / 2), slack / 2)" in fit)
ck("fill/landscape/duo no offset", "guard !isDuo, viewport.height > viewport.width" in fit
   and "guard slack > 2 else { return 0 }" in fit)

# 视频：经典+上游共用 DYClosedPortraitAlignment
duo = read("dou-yixia/DouyinDuoLayout.swift")
ck("video uses shared offset", "DYVideoFit.mediaCenterOffset(" in duo
   and "mediaTopReserve(safeTop: DYDuoMetrics.windowSafeTop)" in duo
   and "mediaBottomReserve(safeBottom: DYDuoMetrics.windowBottomInset)" in duo)
ck("video old bias gone", "fitVerticalBias" not in duo)

# 图文
gal = read("dou-yixia/DYGalleryMusic.swift")
ck("gallery reserves", "var topReserve: CGFloat = 0" in gal and "var bottomReserve: CGFloat = 0" in gal)
ck("gallery padded+fill center", ".padding(.top, topReserve)" in gal and ".padding(.bottom, bottomReserve)" in gal
   and gal.count(".frame(maxWidth: .infinity, maxHeight: .infinity)") >= 2)
feed = read("dou-yixia/DouyinFeedView.swift")
ck("gallery shared reserves", "topReserve: DYVideoFit.mediaTopReserve(safeTop: insets.top)" in feed
   and "bottomReserve: DYVideoFit.mediaBottomReserve(safeBottom: insets.bottom)" in feed
   and "topReserve: cleanScreen ? 0 : DYVideoFit.mediaTopReserve(safeTop: insets.top)" in feed)

# 直播：推荐流直播页 + 直播间整屏 + 预览封面
warm = read("dou-yixia/DYFeedLiveWarm.swift")
ck("feed live shared offset", "y: g.size.height / 2 + DYVideoFit.mediaCenterOffset(" in warm)
room = read("dou-yixia/DouyinLiveRoom.swift")
ck("live room shared offset", room.count("DYVideoFit.mediaCenterOffset(") == 2
   and "shown.layout == .existing ? DYVideoFit.mediaCenterOffset(" in room)

failed = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(("PASS " if ok else "FAIL ") + n)
sys.exit(1 if failed else 0)
