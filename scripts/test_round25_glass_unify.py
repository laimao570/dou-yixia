#!/usr/bin/env python3
"""第二十五轮追加：全玻璃统一底部胶囊配方（单一组件）。"""
import pathlib,sys,re
root=pathlib.Path(__file__).resolve().parent.parent
theme=(root/"DouDuo/Theme.swift").read_text()
allswift="\n".join(p.read_text(errors='ignore') for p in (root/"DouDuo").glob("*.swift"))
fails=[]
def ck(n,c):
 print(("PASS " if c else "FAIL ")+n)
 if not c: fails.append(n)
ck("单一组件", theme.count("struct DDLiquidGlassModifier")==1)
ck("glassEffect只一处", allswift.count(".glassEffect(")==1 and ".glassEffect(glass, in: shape)" in theme)
ck("Glass.clear只一处", allswift.count("Glass.clear.tint")==1)
ck("底衬只一处配方", theme.count("shape.fill(DDPalette.glassBacking)")==1)
ck("无面板第二底衬", "glassPanelBacking" not in allswift)
ck("无手写胶囊玻璃", "Capsule().fill(DDPalette.glassBacking)" not in allswift)
ck("阴影统一", theme.count(".shadow(color: .black.opacity(0.16), radius: 14, y: 5)")==1)
ck("边缘层统一", theme.count("DDGlassRefractionEdge(shape: shape)")==1)
for name in ["ddLiquidGlassCapsule","ddLiquidGlassCircle","ddLiquidGlassCard","ddLiquidGlassFan","ddSystemGlassStatic","ddGlassButton"]:
 ck(f"入口{name}走同一组件", name in theme)
ck("静态入口不再零采样", "sampling: false" not in theme and "零采样" not in theme.split("ddSystemGlassStatic")[1].split("ddGlassCircle")[0])
ck("扇形收起停采样", "sampling: expanded" in theme)
ck("播放钮同口径", "ddSystemGlassStatic(in: .circle)" in (root/"DouDuo/ShortVideoPlayer.swift").read_text())
ck("底部胶囊同入口", "ddLiquidGlassCapsule()" in (root/"DouDuo/DYNavigationDock.swift").read_text())
ck("无旧tint参数调用", not re.search(r"ddLiquidGlass\([^)]*tint:", allswift, re.S))
print(f"\n{16-len(fails)}/16 passed" if not fails else f"\nFAILED {fails}")
sys.exit(1 if fails else 0)
