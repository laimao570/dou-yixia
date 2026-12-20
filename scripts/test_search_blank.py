#!/usr/bin/env python3
"""搜索页大片空白防回归：筛选条横向 ScrollView 必须定高，结果区占满剩余。"""
from pathlib import Path
root = Path(__file__).resolve().parent.parent
checks = []
def has(file, needle, label):
    checks.append((label, needle in (root / file).read_text(encoding="utf-8")))

has("dou-yixia/DYSearchPresentation.swift", ".frame(height: 34)", "筛选条定高34不贪高")
has("dou-yixia/DouyinExtras.swift", ".frame(maxWidth: .infinity, maxHeight: .infinity)", "综合结果占满剩余")
has("dou-yixia/DouyinExtras.swift", "DYSearchTabBar(tabs: tabs", "分类标签栏存在")
has("dou-yixia/DouyinExtras.swift", "DYSearchChips(words: state.guide", "官方细分词存在")

failed = [l for l, ok in checks if not ok]
for l, ok in checks: print(("PASS " if ok else "FAIL ") + l)
print(f"{len(checks)-len(failed)}/{len(checks)} passed")
raise SystemExit(1 if failed else 0)
