#!/usr/bin/env python3
"""全局流畅：正式包诊断探针/遥测/发热浮窗已删，功能保留。"""
import pathlib
root = pathlib.Path(__file__).resolve().parent.parent
src = root / "dou-yixia"
all_swift = "\n".join(p.read_text(errors="ignore") for p in src.glob("*.swift"))
pbx = (root / "dou-yixia.xcodeproj/project.pbxproj").read_text(errors="ignore")
checks = []
def chk(name, ok): checks.append((name, ok))
for f in ["DYSwipeProbe.swift", "DDGPUProbe.swift", "DDHeatMonitor.swift"]:
    chk(f"{f} deleted", not (src / f).exists() and f not in pbx)
for sym in ["DYSwipeProbe.", "DDGPUProbe.", "DYBoostProbe", "DDHeatMonitor", "DDHeatHUD"]:
    chk(f"{sym} no refs", sym not in all_swift)
tel = (src / "DYPlaybackTelemetry.swift").read_text()
chk("telemetry no KVO", "observe(\\.timeControlStatus" not in tel)
chk("telemetry no 8ms poll", "0.008" not in tel)
chk("telemetry keeps bufferedAhead", "static func bufferedAhead" in tel)
chk("telemetry keeps comment timing", "DYCommentTiming.videoBegan" in tel)
chk("setup preserved", "setup()" in (src / "ShortVideoPlayer.swift").read_text())
failed = [n for n, ok in checks if not ok]
for n, ok in checks: print(("PASS " if ok else "FAIL ") + n)
print(f"{len(checks)-len(failed)}/{len(checks)}")
raise SystemExit(1 if failed else 0)
