#!/usr/bin/env python3
"""滑动卡顿（与玻璃无关）静态断言：分页/播放器/手势面/弹幕/图片/列表的每帧与每轮 body 成本。"""
import pathlib, sys
ROOT = pathlib.Path(__file__).resolve().parents[1]
SRC = ROOT / "dou-yixia"
def read(n): return (SRC / n).read_text()
checks = []
def ck(name, ok): checks.append((name, bool(ok)))

pager = read("DYFeedPager.swift")
ck("分页器ids每轮只map一次", pager.count("items.map(\\.id)") == 1 and "let ids = items.map" in pager)
ck("分页器slots复用当前下标", "slots(currentIndex: currentIndex)" in pager and "private func slots(currentIndex: Int)" in pager)

paging = read("DYPagingSpeed.swift")
ck("收尾tick不逐帧线性找页", "targetIndex" in paging and "allIDs[$0] == targetID" in paging)
ck("realign正常对齐不拼诊断日志", "DDROTATE check" not in paging)

host = read("DYRecommendFeedHost.swift")
ck("缓存聚焦ahead封顶12", host.count("prefix(12)") == 2 and "Array(feed.items.dropFirst(i + 1))" not in host)

player = read("ShortVideoPlayer.swift")
ck("lastNowPlaying不在@State", "@State private var lastNowPlaying" not in player and "tickBox.lastNowPlaying" in player)
ck("拖动预览状态隔离", "@State private var seekPreview" not in player and "DDSeekBox" in player and player.count("DDSeekReader(box: seekBox)") == 2)

feed = read("DouyinFeedView.swift")
ck("视频页body不直接查盘", "DYVideoCache.localURL(item.id)" not in feed and "offlinePlayback?.localURL()" not in feed)
ck("本地源按条只解析一次", "final class DYLocalSourceBox" in feed and feed.count("localSource.url(for: item.id") == 4)
ck("经典页body不扫窗口", "videoWindow" not in feed and "DYDuoMetrics.windowRightInset" in feed)

dm = read("DYDanmakuEngine.swift")
ck("弹幕时钟校准无变化早退", "lastUpdateSignature" in dm and "signature == lastUpdateSignature" in dm)
ck("弹幕滑动中仍不出新条", "DDScrollGate.shared.paging" in dm)

home = read("DDHomeLayouts.swift")
ck("未点选标题不挂量宽机器", "if !active {" in home and "fixedSize(horizontal: true" in home and ".clipped()" in home and "marqueeBody" in home)
ck("Netflix分行结果缓存", "rowsSignature" in home and "rowCache.rows" in home)

title = read("DouyinExpandableTitle.swift")
ck("标题富文本每轮只算一次", title.count("Text(cap)") == 2 and "Text(caption)" not in title)

failed = [n for n, ok in checks if not ok]
for n, ok in checks: print(("PASS " if ok else "FAIL ") + n)
print(f"{len(checks)-len(failed)}/{len(checks)}")
sys.exit(1 if failed else 0)
