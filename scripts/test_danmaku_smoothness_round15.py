#!/usr/bin/env python3
"""第十五轮弹幕卡顿修复断言：时钟隔离、引擎限流/降帧/不主线程现画、直播弹幕封顶。"""
import pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
def read(p): return (root / p).read_text()
checks = []
def ck(name, cond): checks.append((name, cond))

svp = read("dou-yixia/ShortVideoPlayer.swift")
ck("danmaku clock isolated in store", "DYDanmakuClockStore" in svp and "@State private var dmClock =" not in svp)
ck("only danmaku layer subscribes clock", "DYDanmakuClockLayer(store: dmClockStore" in svp)
ck("lastTick in tick box", "tickBox.lastTick = t.seconds" in svp and "@State private var lastTick" not in svp)

ext = read("dou-yixia/DouyinExtras.swift")
ck("clock store observable", "final class DYDanmakuClockStore: ObservableObject" in ext)
ck("clock layer wrapper", "struct DYDanmakuClockLayer" in ext and "@ObservedObject var store" in ext)

eng = read("dou-yixia/DYDanmakuEngine.swift")
ck("rate cap x2", "density.maxPerSecond * 2" in eng)
# 标准封顶 max(12, lanes*6) 不变，低端机经 DDCompatPerf 再限密度（非低端原样返回 standard）
compat = read("dou-yixia/DDCompatC.swift")
ck("on-screen cap", "let maxOnScreen = DDCompatPerf.danmakuMaxOnScreen(lanes: lanes, standard: max(12, lanes * 6))" in eng
   and "isLowEnd ? min(standard, max(8, lanes * 4)) : standard" in compat)
ck("spawn retry throttled 20hz", "nextSpawnAttempt = t + 0.05" in eng)
ck("no sync draw on main", "if let ready = images[d.id]" in eng and "func image(for" not in eng)
ck("normalized key cache", "keyCache" in eng)
ck("merge signature guard", "lastMergeCount" in eng)
ck("skip render while link running", "if link == nil { render(" in eng)
ck("prerender utility + 2x", "qos: .utility" in eng and "min(window?.screen.scale ?? 2, 2)" in eng)
ck("incremental image evict", "evictImages()" in eng and "images.count > 800" not in eng)
ck("adaptive fps thermal", "thermalState" in eng and "flying.count > 18" in eng)
ck("pool capped", "pool.count < 40" in eng)

live = read("dou-yixia/DYLiveDanmakuView.swift")
ck("live incremental feed", "lastFedID" in live)
ck("live flying cap 24", "flying.count < 24" in live)
ck("live wait drop", "if wait > 2 { return false }" in live)
ck("live batch cap 3", "spawnedThisBatch < 3" in live)

failed = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(("PASS " if ok else "FAIL ") + n)
sys.exit(1 if failed else 0)
