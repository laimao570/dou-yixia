#!/usr/bin/env python3
"""界面模式标题居中 + 直播封面不匹配修复。"""
import pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
home = (root / "dou-yixia/DDHomeLayouts.swift").read_text()
feed = (root / "dou-yixia/DouyinFeedView.swift").read_text()
checks = [
    ("标题居中", 'Text("界面模式")' in home and ".frame(maxWidth: .infinity, alignment: .center)" in home),
    ("直播封面只认直播间封面", "live != nil" in home and "[live?.cover, cover]" in home),
    ("直播候选无头像兜底", "[coverAlt, cover, images.first, live?.cover, author.avatar]" not in home),
    ("推荐直播卡不拿头像当封面", "avatar_large" not in feed),
    ("封面绑定条目防串图", "shownID == item.id" in home and "shownID = id" in home),
    ("封面等比填充不拉伸", "GeometryReader { geo in" in home and "scaledToFill()" in home),
]
bad = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(("PASS " if ok else "FAIL ") + n)
sys.exit(1 if bad else 0)
