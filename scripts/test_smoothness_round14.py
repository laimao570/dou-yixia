#!/usr/bin/env python3
"""第十四轮流畅度优化断言：图片去重/后台解码、预热错峰、tick 节流、模糊降采样、轮询放宽。"""
import pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
def read(p): return (root / p).read_text()
checks = []
def ck(name, cond): checks.append((name, cond))

img = read("dou-yixia/CachedAsyncImage.swift")
ck("thumb inflight dedup", "thumbInflight" in img and "makeThumb" in img)
ck("background decode cap 2048", "decodeFull" in img and "maxPixel: 2048" in img)
ck("gif kept", "0x47, 0x49, 0x46, 0x38" in img)
ck("identity guard", "uiImage !== hit" in img)

pre = read("dou-yixia/DYPreloader.swift")
ck("preload stagger 120ms", "milliseconds(120)" in pre)
ck("gallery thumb prefetch", "loadThumb(c, maxPixel: 900)" in pre)
ck("cover prefetch utility", "Task(priority: .utility) { if art" in pre)

svp = read("dou-yixia/ShortVideoPlayer.swift")
ck("tick box no state churn", "DDTickBox" in svp and "tickBox.count % 2 == 0" in svp)
ck("waiting report dedup", "lastWaitingReported != waiting" in svp)

ck("profile blur thumb 480", "thumbnailMaxPixel: 480" in read("dou-yixia/DouyinExtras.swift"))
ck("live audio blur thumb 360", "thumbnailMaxPixel: 360" in read("dou-yixia/DYLiveAudioOnlyCover.swift"))
ck("message poll 3s", "消息页" not in read("dou-yixia/DouyinMessages.swift") or "seconds(3)) } catch { return }" in read("dou-yixia/DouyinMessages.swift"))
ck("near-black cache", "nearBlackCache" in read("dou-yixia/DDHomeLayouts.swift"))

failed = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(("PASS " if ok else "FAIL ") + n)
sys.exit(1 if failed else 0)
