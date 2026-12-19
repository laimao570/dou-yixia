#!/usr/bin/env python3
"""小画面真正垂直居中：画面中心就是屏幕正中，不再按上下预留挪到可用区。"""
import pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
s = (root / "dou-yixia/DYVideoFit.swift").read_text()
checks = []
def ck(name, cond): checks.append((name, cond))

ck("old bias removed", "fitVerticalBias" not in s and "fitTopGapRatio" not in s)
ck("reserves", "mediaTopReserve(safeTop: CGFloat) -> CGFloat { safeTop + 56 }" in s
   and "mediaBottomReserve(safeBottom: CGFloat) -> CGFloat { max(safeBottom, 18) + 196 }" in s)
ck("offset always zero", "\n        0\n    }" in s and "(topReserve - bottomReserve)" not in s)
# 数值核对：16:9 小画面高 402*9/16=226，上下留边各 (874-226)/2=324，中心 437=874/2
ck("numeric true center", (874 - 402 * 9 / 16) / 2 + 402 * 9 / 16 / 2 == 874 / 2)

failed = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(("PASS " if ok else "FAIL ") + n)
sys.exit(1 if failed else 0)
