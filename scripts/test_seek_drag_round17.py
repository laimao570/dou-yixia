#!/usr/bin/env python3
"""第十七轮追加：进度条拖动 bug + 消息页搜索圆钮拖动修复静态断言。"""
import pathlib
root = pathlib.Path(__file__).resolve().parent.parent
player = (root / "dou-yixia/ShortVideoPlayer.swift").read_text()
dock = (root / "dou-yixia/DYNavigationDock.swift").read_text()
checks = [
    # 进度条：绝对定位映射，手指在哪进度到哪
    ("进度条绝对定位", "let x = v.location.x - 16 * ui - knobR" in player
     and "seekPreview = max(0, min(duration, Double(x / usable) * duration))" in player),
    ("进度条不再相对位移", "holdAnchor + v.translation.width" not in player),
    ("滑块中心对齐落点", "let centerX = knobR + usable * frac" in player),
    # 锚点刷真实位置，预览时间/增量跟手
    ("拖动锚点刷真实位置", "refreshCurrentForSeek()" in player
     and "seamAudio.currentMediaTime" in player),
    ("增量按锚点算", player.count("seekDelta = seekPreview - holdAnchor") >= 2
     and "seekDelta = seekPreview - current" not in player),
    ("起手清旧预览图", player.count("previewImage = nil") >= 3),
    # 预览图：比例/清晰度/容差/竞态/节流补发
    ("预览框按视频比例", "let aspect: CGFloat" in player and "boxH * aspect" in player
     and "frame(width: 196 * ui, height: 110 * ui)" not in player),
    ("预览图720保比例", "CGSize(width: 720, height: 720)" in player
     and "CGSize(width: 320, height: 180)" not in player),
    ("预览容差0.4秒", player.count("CMTime(seconds: 0.4, preferredTimescale: 600)") >= 2),
    ("预览旧帧不盖新帧", "token == previewGen" in player),
    ("预览节流补发最新落点", "pendingPreviewTime" in player),
    ("松手清预览生成器", "imgGen?.cancelAllCGImageGeneration(); imgGen = nil" in player),
    # 搜索圆钮：baseCenter 不再被 offset 污染，落点本地判定
    ("圆钮原位不减offset", "frame.minX - appliedOffset.width" not in dock
     and "let base = CGPoint(x: frame.minX + buttonCenter.x" in dock),
    ("圆钮落点判定（第十九轮 hitTest 圆内）", "override func hitTest" in dock and "diameter / 2 + 8" in dock),
    ("圆钮位置持久化不变", 'storageKey + "_x"' in dock and 'storageKey + "_y"' in dock),
    ("圆钮轻点判定保留（第十九轮 UIKit 识别器）", "UITapGestureRecognizer" in dock and "override func hitTest" in dock),
]
failed = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(("PASS " if ok else "FAIL ") + n)
raise SystemExit(1 if failed else 0)
