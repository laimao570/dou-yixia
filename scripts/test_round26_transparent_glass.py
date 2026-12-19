#!/usr/bin/env python3
"""第二十六轮：透明玻璃去白色外罩 + 去掉设为特别关注菜单项。"""
import pathlib,sys
root=pathlib.Path(__file__).resolve().parent.parent
theme=(root/"dou-yixia/Theme.swift").read_text()
allswift="\n".join(p.read_text(errors='ignore') for p in (root/"dou-yixia").glob("*.swift"))
extras=(root/"dou-yixia/DouyinExtras.swift").read_text()
author=extras[extras.index('struct DYAuthorScreen'):]
fails=[]
def ck(n,c):
 print(("PASS " if c else "FAIL ")+n)
 if not c: fails.append(n)
ck("无旧白色底衬", "glassBacking" not in allswift)
ck("无tint白雾", "glassTint" not in allswift and ".tint(" not in theme.split("DDLiquidGlassModifier")[1].split("extension View")[0])
ck("浅磨砂Glass.clear折射", allswift.count("Glass.clear.interactive")==1 and "Glass.clear.interactive(interactive)" in theme)
ck("玻璃形态可调换", "浅磨砂" in theme and "常规磨砂" in theme and "case clear, frosted, regular, muse" in theme and "Glass.regular.interactive(interactive)" in theme)
ck("边缘折射保留", "DDGlassRefractionEdge(shape: shape)" in theme and "glassRefraction" in theme)
ck("阴影只投边缘", theme.count(".shadow(")==1 and "悬浮阴影只投边缘描边" in theme)
ck("字前景高对比", "foregroundStyle(DDPalette.textPrimary)" in theme)
ck("选中功能色保留", "tintOverlay.opacity(0.22)" in theme)
ck("菜单无特别关注", "设为特别关注" not in author and "取消特别关注" not in author and "douyin.author.special" not in author)
ck("菜单拉黑保留", "douyin.author.block" in author and "confirmBlock = true" in author)
ck("无toggleSpecial残留", "toggleSpecial" not in extras and "specialFollowed" not in extras)
print(f"\n{11-len(fails)}/11 passed" if not fails else f"\nFAILED {fails}")
sys.exit(1 if fails else 0)
