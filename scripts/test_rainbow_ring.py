#!/usr/bin/env python3
"""删底部进度条，右下悬浮菜单外加一圈彩虹进度（像 DouDuo 胶囊外圈）。"""
import pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
player = (root / "dou-yixia/ShortVideoPlayer.swift").read_text()
feed = (root / "dou-yixia/DouyinFeedView.swift").read_text()
fit = (root / "dou-yixia/DYVideoFit.swift").read_text()
checks = []
def ck(name, cond): checks.append((name, cond))

ck("bottom bar gone", "private func progressBar" not in player
   and '"douyin.progress"' not in player and "barWidth" not in player)
ck("trackY helper gone", "progressTrackY" not in fit and "progressTrackY" not in player)
ck("shared progress", "final class DDMenuProgress: ObservableObject" in player
   and "static let shared = DDMenuProgress()" in player)
ck("only active page publishes", "if isActive && !seeking" in player
   and "if isActive && seeking" in player and "guard isActive else { return }" in player)
ck("seek follows ring", "publishMenuProgress()" in player
   and ".ddOnChange(of: seeking) { _, _ in publishMenuProgress() }" in player and ".ddOnChange(of: duration) { _, _ in publishMenuProgress() }" in player)
ck("ring on avatar", "DYMenuRainbowRingReader().frame(width: 67, height: 67)" in feed)
ck("ring isolated reader", "private struct DYMenuRainbowRingReader: View" in feed
   and "@ObservedObject private var progress = DDMenuProgress.shared" in feed)
ck("rainbow conic", "gradient.type = .conic" in feed and "saturation: 0.5" in feed)
ck("top clockwise", "startAngle: -.pi / 2" in feed and "clockwise: true" in feed)
ck("ca strokeEnd tween", 'CABasicAnimation(keyPath: "strokeEnd")' in feed)
ck("spin slow", "a.duration = 8" in feed and "isReduceMotionEnabled" in feed)
ck("seeking thicker", "seeking ? 4.5 : 3" in feed)
ck("no hit testing", "isUserInteractionEnabled = false" in feed)
failed = [n for n, ok in checks if not ok]
for n, ok in checks: print(("PASS " if ok else "FAIL ") + n)
print(f"{len(checks)-len(failed)}/{len(checks)}")
sys.exit(1 if failed else 0)
