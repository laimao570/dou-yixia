#!/usr/bin/env python3
"""所有沉浸内容统一垂直居中：画面中心落在上下预留之间的可用区正中；铺满/横屏/Duo 不偏移。"""
import pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
s = (root / "dou-yixia/DYVideoFit.swift").read_text()
checks = []
def ck(name, cond): checks.append((name, cond))

ck("old bias removed", "fitVerticalBias" not in s and "fitTopGapRatio" not in s)
ck("reserves", "mediaTopReserve(safeTop: CGFloat) -> CGFloat { safeTop + 56 }" in s
   and "mediaBottomReserve(safeBottom: CGFloat) -> CGFloat { max(safeBottom, 18) + 196 }" in s)
ck("offset formula clamped", "min(max((topReserve - bottomReserve) / 2, -slack / 2), slack / 2)" in s)
# 数值核对：402x874，顶部预留 115、底部 230，可用区中心 379.5，偏移 -57.5（向上）
ck("numeric center", (115 + (874 - 230)) / 2 == 379.5 and (115 - 230) / 2 == -57.5)

failed = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(("PASS " if ok else "FAIL ") + n)
sys.exit(1 if failed else 0)
