#!/usr/bin/env python3
"""第二十轮追加：全局液态玻璃 chrome 层 + 流畅度口径（层数受控/收起不采样/发热降级）。"""
import pathlib, re
root = pathlib.Path(__file__).resolve().parent.parent
src = {p.name: p.read_text() for p in (root / "DouDuo").glob("*.swift")}
theme = src["Theme.swift"]
all_src = "\n".join(src.values())
checks = [
    ("统一入口 DDLiquidGlass", "enum DDLiquidGlass" in theme and "func ddLiquidGlass<" in theme),
    ("圆/胶囊/卡/扇形四口径", all(x in theme for x in
        ["ddLiquidGlassCircle", "ddLiquidGlassCapsule", "ddLiquidGlassCard", "ddLiquidGlassFan"])),
    ("发热降级", "thermal != .serious && thermal != .critical" in theme),
    ("低电量降级", "isLowPowerModeEnabled" in theme),
    ("降级静态材质兜底", "shape.fill(DDPalette.elevated.opacity(0.94))" in theme),
    ("tint 跟随系统色板", "tint: Color? = DDPalette.glassTint" in theme),
    ("扇形收起 identity 不采样", "expanded && DDLiquidGlass.enabled" in theme and ": .identity" in theme),
    ("真 glassEffect 只在 Theme 一处", all("glassEffect" not in s for n, s in src.items() if n != "Theme.swift")),
    ("悬浮胶囊玻璃", src["DDHomeLayouts.swift"].count("ddLiquidGlassCapsule()") >= 1
     and src["DYNavigationDock.swift"].count("ddLiquidGlassCapsule()") >= 1),
    ("搜索圆钮玻璃", "ddLiquidGlassCircle()" in src["DDHomeLayouts.swift"]
     and "ddLiquidGlassCircle()" in src["DYNavigationDock.swift"]),
    ("模式按钮玻璃", src["DDHomeLayouts.swift"].count("ddLiquidGlassCircle()") >= 2),
    ("视频扇形展开才玻璃", src["DouyinFeedView.swift"].count("ddLiquidGlassFan(expanded: railExpanded)") == 2),
    ("消息扇形展开才玻璃", "ddLiquidGlassFan(expanded: showCategoryFan)" in src["DouyinMessages.swift"]),
    ("扇形容器合并采样", "GlassEffectContainer(spacing: 18)" in src["DouyinFeedView.swift"]
     and "GlassEffectContainer(spacing: 18)" in src["DouyinMessages.swift"]),
    ("设置分组整卡一块", "ddLiquidGlassCard(cornerRadius: 26)" in src["DYSettingsScreen.swift"]),
    ("发现行玻璃卡", "ddLiquidGlassCard(cornerRadius: 20, interactive: true)" in src["DDHomeLayouts.swift"]),
    ("HUD/横幅/引导玻璃", "ddLiquidGlass(in: .capsule" in src["DYActionHUD.swift"]
     and "ddLiquidGlass(in: .rect(cornerRadius: 18)" in src["DYDMBanner.swift"]
     and "ddLiquidGlassCard(cornerRadius: 22)" in src["DYGestureGuide.swift"]),
    ("聊天输入条玻璃", src["DYChatComposer.swift"].count("ddLiquidGlassCapsule(interactive: false)") == 3),
    ("列表内容区不玻璃化", "ddLiquidGlass" not in src.get("DYConversationCell.swift", "")
     and "ddLiquidGlass" not in src.get("CachedAsyncImage.swift", "")),
    ("消息搜索框保持实色", "DDPalette.elevated, in: .capsule" in src["DouyinMessages.swift"]),
    ("压视频常驻控件保持静态", "func ddGlassCircle" in theme and "ddMediaGlassCircle()" in src["DYRailCapsule.swift"]),
    ("玻璃点位受控", len(re.findall(r"ddLiquidGlass", all_src)) < 60),
]
failed = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(("PASS " if ok else "FAIL ") + n)
raise SystemExit(1 if failed else 0)
