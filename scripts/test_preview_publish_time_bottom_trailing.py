#!/usr/bin/env python3
"""预览卡发布时间放右下角，作者行只剩头像+作者名完整显示，其他不动。"""
from pathlib import Path

src = (Path(__file__).resolve().parent.parent / "dou-yixia" / "DDHomeLayouts.swift").read_text()
card = src[src.index("private func previewCard"):src.index("/// 预览卡单项数据")]

author_row = card[card.index("DDLayoutAvatar(url: item.author.avatar, size: 22)"):
                  card.index("点开直播间")]
checks = [
    ("作者行无日期", "publicationText" not in author_row),
    ("作者名保留", "DDStaticAuthorName(text: item.author.name, font: .subheadline, color: subFg)" in author_row),
    ("日期只出现一次", card.count("item.publicationText()") == 1),
    ("日期在数据之后", card.index("item.publicationText()") > card.index("previewStat(\"arrowshape.turn.up.right.fill\"")),
    ("Spacer顶到底部", "Spacer(minLength: 6)" in card),
    ("日期右对齐", ".frame(maxWidth: .infinity, alignment: .trailing)" in card),
    ("右栏与封面同高", ".frame(maxWidth: .infinity, minHeight: 171, alignment: .topLeading)" in card),
    ("按钮不变", "点开全屏播放" in card and "Capsule().fill(Color.red)" in card),
    ("四项数据不变", all(k in card for k in ["item.stats.digg", "item.stats.comment",
                                              "item.stats.collect", "item.stats.share"])),
]
for name, ok in checks:
    print(("PASS" if ok else "FAIL"), name)
raise SystemExit(0 if all(ok for _, ok in checks) else 1)
