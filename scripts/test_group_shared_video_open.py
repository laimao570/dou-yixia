#!/usr/bin/env python3
"""群聊分享视频打不开：原生详情空包须回落网页，详情兜底须真走网页。"""
import pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent / "dou-yixia"
native = (root / "DYNativeJS.swift").read_text()
bridge = (root / "DouyinBridge+More.swift").read_text()
feed = (root / "DouyinFeedView.swift").read_text()
checks = [
    ("原生详情空包回落" , 'name.contains("/aweme/detail/")' in native and "fallback detail-empty" in native),
    ("详情兜底走网页", "forcePage: true" in bridge and "page-fallback ok" in bridge),
    ("不再重跑原生兜底", "native-fallback ok" not in bridge),
    ("call 支持 forcePage", "forcePage: Bool = false" in feed and "if !forcePage, DYNative.enabled" in feed),
    ("nativeOnly 不回落", "guard !DYNative.nativeOnly else { throw first }" in bridge),
]
bad = [n for n, ok in checks if not ok]
for n, ok in checks: print(("PASS " if ok else "FAIL ") + n)
sys.exit(1 if bad else 0)
