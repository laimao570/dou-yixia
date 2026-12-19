#!/usr/bin/env python3
"""滑动快进按原版恢复：不做边缘仲裁，调用方决定横滑归谁。

原版分工（docs/ui-modes.md）：经典模式横滑切频道，默认/简洁/极简横滑快进快退。
旧模式下线后只剩经典页，快进被带没了。恢复办法同原版 DYUpstreamVideoPage：
推荐流不传 onChannelDrag/onSwipe，整屏横滑走 onSeek；频道点顶部标签切换。
独立播放页（onChannelDrag 为 nil）保持原经典左滑作者/右滑关注。
"""
import pathlib
root = pathlib.Path(__file__).resolve().parent.parent
gesture = (root / "dou-yixia/PlayerGestureView.swift").read_text()
player = (root / "dou-yixia/ShortVideoPlayer.swift").read_text()
feed = (root / "dou-yixia/DouyinFeedView.swift").read_text()
checks = [
    ("无边缘仲裁", "PanMode" not in gesture and "edgeNavWidth" not in gesture),
    ("原版优先级频道拖动", "if parent.onHorizontalDrag != nil || parent.onHorizontalDragEnd != nil {" in gesture),
    ("原版优先级导航", "if let navigate = parent.onHorizontalSwipe {" in gesture),
    ("原版快进回调", "case .began: parent.onSeekBegan()" in gesture
     and "case .changed: parent.onSeekChanged(g.translation(in: v).x, v.bounds.width)" in gesture
     and "case .ended, .cancelled, .failed: parent.onSeekEnded()" in gesture),
    ("经典页不传频道拖动", "onHorizontalDrag: cleanScreen ? nil : onChannelDrag" not in feed),
    ("独立页保留左滑作者", "onSwipeLeft: onChannelDrag == nil && !cleanScreen ? { (onNavigateLeft ?? onAuthor)() } : nil" in feed),
    ("长按菜单不算导航", "navigationSwipes: onSwipeLeft != nil || onSwipeRight != nil || onHorizontalDrag != nil" in player),
    ("快进公式原版", "seekPreview = max(0, min(duration, holdAnchor + dx / max(w, 1) * duration * 0.9))" in player),
    ("预览卡片", "if let img = previewImage" in player and "requestPreview(seekPreview)" in player),
    ("时间总时长绿色秒数", 'Text(fmt(seekPreview))' in player
     and 'Text("/ " + fmt(duration))' in player
     and "seekDelta >= 0 ? Color.green : Color.orange" in player),
    ("中间显示预览", "seekFingerX = nil" in player),
    ("彩虹环进度跟随", "let pos = seeking ? seekPreview : current" in player
     and "DDMenuProgress.shared.update(" in player),
    ("底部进度条已删", "private func progressBar" not in player),
    ("竖滑仍让分页", "verticalFirst: true" in player),
]
failed = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(("PASS " if ok else "FAIL ") + n)
raise SystemExit(1 if failed else 0)
