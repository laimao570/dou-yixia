#!/usr/bin/env python3
"""第二十二轮：所有玻璃统一成截图悬浮按钮外围的系统效果（清透白玻璃+细描边），文字高对比。"""
import pathlib
root = pathlib.Path(__file__).resolve().parent.parent
src = {p.name: p.read_text() for p in (root / "DouDuo").glob("*.swift")}
theme = src["Theme.swift"]
all_src = "\n".join(src.values())

def lum(rgb):
    def f(c):
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    r, g, b = (f(c) for c in rgb)
    return 0.2126 * r + 0.7152 * g + 0.0722 * b

def contrast(a, b):
    la, lb = lum(a), lum(b)
    return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)

def over(fg, alpha, bg):  # fg alpha 合成到 bg（最坏情况：压纯黑/纯白视频）
    return tuple(alpha * f + (1 - alpha) * b for f, b in zip(fg, bg))

# 浅色玻璃压纯黑视频：底衬白 0.86 合成后仍近白，主/次字对比达标
light_panel = over((1, 1, 1), 0.80, (0, 0, 0))
dark_panel = over((0.071, 0.090, 0.188), 0.78, (1, 1, 1))
checks = [
    ("外圈同款清透底衬", "glassBacking = dyn(rgb(1, 1, 1, 0.80), rgb(0.071, 0.090, 0.188, 0.78))" in theme),
    ("外圈同款低tint不糊", "glassTint = dyn(rgb(1, 1, 1, 0.30), rgb(0.106, 0.133, 0.278, 0.36))" in theme),
    ("选中内胶囊色", "glassSelected = dyn(rgb(0, 0, 0, 0.08), rgb(1, 1, 1, 0.18))" in theme),
    ("细描边", "glassStroke = dyn(rgb(0, 0, 0, 0.14), rgb(1, 1, 1, 0.38))" in theme
     and theme.count("lineWidth: 0.8") >= 2),
    ("中央玻璃常垫底衬", ".background { shape.fill(DDPalette.glassBacking) }" in theme),
    ("扇形常垫底衬", ".background { Circle().fill(DDPalette.glassBacking) }" in theme),
    ("悬浮软阴影", "floatingShadow" in theme and "radius: floatingShadow ? 14 : 0" in theme),
    ("面板不再无tint灰蒙", "tint: nil" not in src["DouyinDuoLayout.swift"]
     and "ddLiquidGlass(in: shape, interactive: false)" in src["DouyinDuoLayout.swift"]),
    ("次字对比加强", "rgb(0.300, 0.300, 0.345)" in theme and "rgb(0.820, 0.831, 0.902)" in theme),
    ("浅玻璃压纯黑主字对比>=7", contrast((0.063, 0.071, 0.086), light_panel) >= 7),
    ("浅玻璃压纯黑次字对比>=4.5", contrast((0.300, 0.300, 0.345), light_panel) >= 4.5),
    ("深玻璃压纯白主字对比>=7", contrast((1, 1, 1), dark_panel) >= 7),
    ("深玻璃压纯白次字对比>=4.5", contrast((0.820, 0.831, 0.902), dark_panel) >= 4.5),
    ("经典胶囊字跟系统", "private var ink: Color { DDPalette.textPrimary }" in src["DYNavigationDock.swift"]),
    ("两套底栏选中胶囊", src["DYNavigationDock.swift"].count("DDPalette.glassSelected") >= 1
     and src["DDHomeLayouts.swift"].count("DDPalette.glassSelected") >= 1),
    ("视频扇形字跟系统", "railFanItem(DDPalette.textPrimary" in src["DouyinFeedView.swift"]
     and ".foregroundStyle(DDPalette.textSecondary)" in src["DouyinFeedView.swift"]),
    ("HUD横幅浅玻璃深字", "tint: Color.black" not in src["DYActionHUD.swift"]
     and "tint: Color.black" not in src["DYDMBanner.swift"]
     and "DDPalette.textPrimary" in src["DYDMBanner.swift"]),
    ("搜索框清透底衬描边", "Capsule().fill(DDPalette.glassBacking)" in src["DouyinExtras.swift"]),
    ("评论输入胶囊清透底衬描边", "Capsule().fill(DDPalette.glassBacking)" in src["DouyinFeedView.swift"]),
    ("无玻璃tint直铺", ".background(DDPalette.glassTint" not in all_src
     and "fill(DDPalette.glassTint)" not in all_src),
    ("静态玻璃同配方零采样", "func ddSystemGlassStatic" in theme
     and "shape.fill(DDPalette.glassBacking)" in theme
     and ".environment(\\.dyOnSystemGlass, true)" in theme
     and "fillOpacity: Double = 0.80" in theme),
    ("媒体圆钮胶囊走静态白玻璃", "ddSystemGlassStatic(in: .circle, tintOverlay: tint)" in theme
     and "ddSystemGlassStatic(in: .capsule)" in theme
     and "Color.black.opacity(DDCapsule.fillOpacity)" not in theme),
    ("玻璃上无白字", "foregroundStyle(DDPalette.onMedia)" not in theme.split("ddSystemGlassStatic")[1].split("enum WuWeiDesign")[0]
     and "onGlass && !slot.tintIsActive ? DDPalette.textPrimary" in src["DYRailCapsule.swift"]
     and "onGlass && !tintIsActive ? DDPalette.textPrimary" in src["DYConceptChrome.swift"]),
    ("概念导航更多面板同口径", src["DYConceptChrome.swift"].count("ddSystemGlassStatic") >= 5
     and "Color.black.opacity(0.92)" not in src["DYConceptChrome.swift"]
     and "Color.black.opacity(0.55)" not in src["DYConceptChrome.swift"]
     and "Color.black.opacity(0.85)" not in src["DYConceptChrome.swift"]),
    ("工具栏胶囊同口径", src["DYNavigationDock.swift"].count("ddSystemGlassStatic(in: .capsule)") == 2
     and "Color.black.opacity(0.62)" not in src["DYNavigationDock.swift"]),
    ("输入搜索商品同口径", "ddSystemGlassStatic(in: .capsule)" in src["DYDanmakuInput.swift"]
     and "ddSystemGlassStatic(in: .capsule)" in src["DYProductPill.swift"]
     and "Capsule().fill(DDPalette.glassBacking)" in src["DouyinFeedView.swift"]),
    ("提示胶囊同口径", all("ddSystemGlassStatic(in: .capsule)" in src[n] for n in
     ["DouyinExtras.swift", "DouyinLiveRoom.swift", "DDHomeLayouts.swift", "DouyinMessages.swift"])),
    ("保流畅收起不采样", "expanded && DDLiquidGlass.enabled" in theme
     and "thermal != .serious" in theme and "isLowPowerModeEnabled" in theme),
    ("无融合容器", "GlassEffectContainer(spacing" not in all_src),
    ("我的发布作品外圈玻璃", 'Label("发布作品"' in src["DouyinExtras.swift"]
     and src["DouyinExtras.swift"].count("ddSystemGlassStatic(in: .capsule)") >= 3
     and ".tint(.pink)\n                .padding(.horizontal, 16).padding(.bottom, 10)" not in src["DouyinExtras.swift"]
     and "Color.pink.opacity(0.22)" not in src["DouyinExtras.swift"]),
    ("换账号箭头外圈玻璃", '"arrowtriangle.down.fill"' in src["DouyinExtras.swift"]
     and "ddSystemGlassStatic(in: .circle)" in src["DouyinExtras.swift"]
     and "Color.primary.opacity(0.1), in: Circle()" not in src["DouyinExtras.swift"]),
    ("发布箭头字高对比", src["DouyinExtras.swift"].count("foregroundStyle(DDPalette.textPrimary)") >= 3),
]
failed = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(("PASS " if ok else "FAIL ") + n)
print(f"{len(checks) - len(failed)}/{len(checks)}")
raise SystemExit(1 if failed else 0)
