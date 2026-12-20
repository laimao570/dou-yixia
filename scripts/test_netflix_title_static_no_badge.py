#!/usr/bin/env python3
"""洋洋 2026-12-20：Netflix 点击后原视频下方标题不滚动；
下方预览照常静音播放，但左上角无「静音预览」徽标。其他不改。"""
import pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
home = (root / "dou-yixia/DDHomeLayouts.swift").read_text()
thumb = home.split("private func thumbCell")[1].split("private func previewCard")[0]
preview = home.split("private func previewCard")[1].split("private var hotPosters")[0]
checks = []
def ck(name, cond): checks.append((name, bool(cond)))

ck("原视频下方标题不滚动", "rewind: true, active: false" in thumb
   and "active: selected" not in home)
ck("点选展开预览逻辑不变", "selectedPreviewID = selected ? nil : item.id" in thumb
   and "previewCard(selected)" in home)
ck("预览卡标题照旧", "font: .headline, color: fg, rewind: true, active: true" in preview)
ck("预览照常静音播放", "DDNetflixPreviewLayer(player: previewPlayer.player)" in preview
   and home.count("player.isMuted = true") >= 3 and "player.volume = 0" in home)
ck("无静音预览徽标", 'Label("静音预览"' not in home
   and "speaker.slash.fill" not in home
   and ".overlay(alignment: .topLeading)" not in preview)
ck("时长徽标保留", preview.count("DDDurationBadge(item: item).fixedSize().padding(5)") == 1)
ck("点开全屏不变", "previewPlayer.stop()" in preview and "点开全屏播放" in preview)

failed = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(("PASS " if ok else "FAIL ") + n)
print(f"\n{len(checks)-len(failed)}/{len(checks)} passed")
sys.exit(1 if failed else 0)
