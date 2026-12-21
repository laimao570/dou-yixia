#!/usr/bin/env python3
"""Bilibili/YouTube: 点标题=静音预览+标题滚动；点封面直达；去除点视频滚标题。"""
import pathlib, sys
s = pathlib.Path('dou-yixia/DDHomeLayouts.swift').read_text()
checks = [
 ("点标题切换预览", "toggleCardPreview" in s and "titleAction: { toggleCardPreview(item) }" in s),
 ("两布局都接标题预览", s.count("titleAction: { toggleCardPreview(item) }") == 2),
 ("封面直达打开", s.count("action: { open(item) }") == 2),
 ("无旧点选滚标题逻辑", "if selectedCardID == item.id { open(item) }" not in s),
 ("标题滚动随预览", s.count("active: titleActive") == 2),
 ("封面原地预览层", s.count("DDNetflixPreviewLayer(player: previewPlayer.player)") >= 3),
 ("静音播放器共用", "let id = layout == .douyin ? selectedPreviewID : selectedCardID" in s),
 ("再点标题收起", "selectedCardID = selectedCardID == item.id ? nil : item.id" in s),
 ("滑出停播", "onDisappear { if selectedCardID == item.id { selectedCardID = nil } }" in s),
 ("热搜海报静态不播", "hotPlayer" not in s and "ensureHotPosterMeta" in s),
]
bad=[n for n,ok in checks if not ok]
for n,ok in checks: print(("PASS " if ok else "FAIL ")+n)
print(f"{len(checks)-len(bad)}/{len(checks)} passed")
sys.exit(1 if bad else 0)
