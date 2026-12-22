#!/usr/bin/env python3
"""视频竖滑流畅度 + 环绕簇对比度断言。"""
import pathlib, sys
ROOT = pathlib.Path(__file__).resolve().parents[1]
SRC = ROOT / "dou-yixia"
def read(n): return (SRC / n).read_text()
checks = []
def ck(name, ok): checks.append((name, bool(ok)))

theme = read("Theme.swift")
# iOS15：@Observable(17+) 改 ObservableObject+@Published；只有 hero 面经
# DDHeroLiquidGlassModifier 订阅滑动闸，非 hero 传 paging:false 不被惊动
ck("滑动降级闸存在", "final class DDScrollGate: ObservableObject" in theme and "@Published private(set) var paging = false" in theme)
ck("滑动中玻璃停采样", "DDHeroLiquidGlassModifier" in theme and "@ObservedObject private var scrollGate = DDScrollGate.shared" in theme and "paging: scrollGate.paging" in theme and "DDLiquidGlassModifierImpl(base: self, paging: false)" in theme and "!paging" in theme)
ck("停稳延迟恢复", "asyncAfter(deadline: .now() + 0.25)" in theme)

paging = read("DYPagingSpeed.swift")
ck("起拖开闸", paging.count("DDScrollGate.shared.begin()") >= 2)
ck("收尾关闸", paging.count("DDScrollGate.shared.end()") >= 4)
ck("预起播提前量收小", "prestartLead: TimeInterval = 0.08" in paging)
ck("当前条变化对齐", "if currentChanged { view.snapToCurrent() }" in paging)

pager = read("DYFeedPager.swift")
ck("分页器无jumpToken状态", "@State private var jumpToken" not in pager and "jumpToken &+=" not in pager)
ck("不可见占位不解封面", "showsCover: abs(slot.index - currentIndex) <= 1" in pager)
ck("挂载平移避开滑动", "while DDScrollGate.shared.paging" in pager)

dm = read("DYDanmakuEngine.swift")
ck("滑动中弹幕不出新条", "DDScrollGate.shared.paging" in dm and "spawn(upTo: t, screen: w)" in dm)

feed = read("DouyinFeedView.swift")
ring = feed[feed.index("private struct DYVideoInteractionCluster"):feed.index("enum DYFormat")]
ck("菜单深色底衬", ".ddMenuGlassCircle(light: !expanded)" in ring and "onMedia: true" in theme)
ck("菜单白图标", "tint: .white" in ring and ".foregroundStyle(.white)" in ring)
ck("菜单计数白字加粗", "weight: .semibold).monospacedDigit()" in ring
   and ".foregroundStyle(.white)" in ring)
ck("菜单无图标文字阴影保流畅", ".shadow(color: .black.opacity(0.45)" not in ring)

for name, ok in checks:
    print(("PASS " if ok else "FAIL ") + name)
bad = [n for n, ok in checks if not ok]
print(f"{len(checks)-len(bad)}/{len(checks)} passed")
sys.exit(1 if bad else 0)
