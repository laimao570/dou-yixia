#!/usr/bin/env python3
"""透明/混合玻璃字看不清修复：只加深透明侧（effective==.clear，含混合悬浮钮），
浅磨砂/常规数值与分支一字不动。"""
import pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
theme = (root / "dou-yixia/Theme.swift").read_text()
rail = (root / "dou-yixia/DYRailCapsule.swift").read_text()
dock = (root / "dou-yixia/DYNavigationDock.swift").read_text()
fails = []
def ck(n, c):
    print(("PASS " if c else "FAIL ") + n)
    if not c: fails.append(n)

# 透明侧加深
ck("透明底衬0.26", "glassClearFill = dyn(rgb(1, 1, 1, 0.26), rgb(0, 0, 0, 0.26))" in theme)
ck("透明专属描边色", "glassClearStroke = dyn(rgb(0, 0, 0, 0.40), rgb(1, 1, 1, 0.68))" in theme)
ck("描边只叠透明侧", "if effective == .clear" in theme
   and "onMedia ? Color.white.opacity(0.68) : DDPalette.glassClearStroke" in theme)
ck("hero透明补底衬", "else if effective == .clear" in theme
   and theme.count("shape.fill(DDPalette.glassClearFill)") == 2)  # 静态 + hero
ck("混合悬浮仍走透明侧", "role == .floating ? .clear : .regular" in theme)
ck("操作列数字透明档升主色", "@ObservedObject private var glassStyleStore = DDGlassStyleStore.shared" in rail
   and "glassStyleStore.style == .clear" in rail
   and "? DDPalette.textPrimary : DDPalette.textSecondary" in rail)
ck("底栏未选中透明档升主色", "@ObservedObject private var glassStyleStore = DDGlassStyleStore.shared" in dock
   and "glassStyleStore.style == .clear ? DDPalette.textPrimary : DDPalette.textSecondary" in dock)

# 浅磨砂/常规不影响
ck("浅磨砂底衬0.34不变", "glassFrost = dyn(rgb(1, 1, 1, 0.34), rgb(0, 0, 0, 0.34))" in theme)
ck("常规底衬0.58不变", "glassRegularFill = dyn(rgb(1, 1, 1, 0.58), rgb(0.05, 0.07, 0.14, 0.58))" in theme)
ck("浅磨砂hero分支不变", "else if effective == .frosted" in theme
   and theme.count("shape.fill(DDPalette.glassFrost)") == 2)
ck("常规hero不补底衬", theme.count("shape.fill(DDPalette.glassRegularFill)") == 1)
ck("共享描边数值不变", "glassStroke = dyn(rgb(0, 0, 0, 0.22), rgb(1, 1, 1, 0.50))" in theme)
ck("档位通透差保留", 0.26 < 0.34 < 0.58)
ck("无新增shadow", theme.count(".shadow(") == 1)
# iOS15分流：glassEffect 只剩 Theme 一处封装内两支（on 真玻璃 / identity 停采样），
# 都被 #available(iOS 26) 包裹，旧系统走 material 兜底，不散落到别处。
ck("glassEffect只在Theme分流两支", theme.count(".glassEffect(") == 2
   and "if #available(iOS 26.0, *)" in theme and "base.glassEffect(.identity, in: shape)" in theme)

print(f"\n{15-len(fails)}/15 passed" if not fails else f"\nFAILED {fails}")
sys.exit(1 if fails else 0)
