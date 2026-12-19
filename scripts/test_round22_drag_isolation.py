#!/usr/bin/env python3
"""第二十二轮追加：视频内短按拖按钮不带动视频/不卡 + Netflix 上方封面不动。"""
import pathlib
root = pathlib.Path(__file__).resolve().parent.parent
dock = (root / "dou-yixia/DYNavigationDock.swift").read_text()
home = (root / "dou-yixia/DDHomeLayouts.swift").read_text()
checks = [
    ("不同时识别", "shouldRecognizeSimultaneouslyWith" in dock
     and "shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }" not in dock),
    ("外层手势等本层失败", "shouldBeRequiredToFailBy" in dock),
    ("认领取消下层触摸", "press.cancelsTouchesInView = true" in dock
     and "press.minimumPressDuration = 0" in dock),
    ("拖动直写跟手", "tx.disablesAnimations = true" in dock),
    ("拖动途中不处理几何回调", "guard !dragging, !scrubbingVisual else { return }" in dock),
    ("拖动无动态阴影", "拖动中不挂动态阴影" in dock
     and "radius: dragging || scrubbingVisual ? 10" not in dock),
    ("轻点搜索保留", "onTap()" in dock),
    ("Netflix点选不自动滚动", 'scrollTo("netflix.preview"' not in home),
    ("上方封面不随点选动画", ".animation(nil, value: selectedPreviewID)" in home),
    ("预览期间上方停轮播", "selectedPreviewID == nil else { return }" in home),
    ("预览卡原地生成保留", "previewCard(selected)" in home and "syncPreviewPlayback()" in home),
]
failed = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(("PASS " if ok else "FAIL ") + n)
raise SystemExit(1 if failed else 0)
