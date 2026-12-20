#!/usr/bin/env python3
"""预览卡四项数据：两列两行完整显示，不再四项挤一行截断。"""
from pathlib import Path

src = (Path(__file__).resolve().parent.parent / "dou-yixia" / "DDHomeLayouts.swift").read_text()
card = src[src.index("private func previewCard"):src.index("/// 预览卡单项数据")]
helper = src[src.index("private func previewStat"):src.index("/// 顶部热搜动态海报")]

checks = [
    ("两列网格", "LazyVGrid(columns:" in card and card.count("GridItem(.flexible()") == 2),
    ("四项齐全", all(k in card for k in
                    ["previewStat(\"heart.fill\", item.stats.digg)",
                     "previewStat(\"ellipsis.bubble\", item.stats.comment)",
                     "previewStat(\"star.fill\", item.stats.collect)",
                     "previewStat(\"arrowshape.turn.up.right.fill\", item.stats.share)"])),
    ("不再一行四 Label", 'Label(DYFormat.count(item.stats.digg)' not in card),
    ("数字不截断", ".fixedSize(horizontal: true, vertical: false)" in helper),
    ("单行静态", ".lineLimit(1)" in helper and "Marquee" not in helper),
    ("大数字缩小兜底", ".minimumScaleFactor(0.8)" in helper),
]
for name, ok in checks:
    print(("PASS" if ok else "FAIL"), name)
raise SystemExit(0 if all(ok for _, ok in checks) else 1)
