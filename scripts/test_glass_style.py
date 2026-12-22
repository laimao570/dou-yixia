#!/usr/bin/env python3
"""玻璃效果：A版透明/浅磨砂/常规三形态 + B版仿Claude混合，设置 → 界面。"""
import pathlib,sys
root=pathlib.Path(__file__).resolve().parent.parent
theme=(root/"dou-yixia/Theme.swift").read_text()
settings=(root/"dou-yixia/DYSettingsScreen.swift").read_text()
allswift="\n".join(p.read_text(errors='ignore') for p in (root/"dou-yixia").glob("*.swift"))
fails=[]
def ck(n,c):
 print(("PASS " if c else "FAIL ")+n)
 if not c: fails.append(n)
ck("枚举四档", "enum DDGlassStyle" in theme and "case clear, frosted, regular, muse" in theme)
ck("默认浅磨砂", "?? .frosted" in theme and "DDGlassStyle.frosted.rawValue" in settings)
ck("同一存储键", theme.count('"douyin_glass_style_v1"')==1 and "DDGlassStyle.key" in settings and "@ObservedObject private var glassStyleStore = DDGlassStyleStore.shared" in theme and "let style = glassStyleStore.style" in theme and "@AppStorage(DDGlassStyle.key)" not in theme)
ck("浅磨砂配方", "Glass.clear.interactive(interactive)" in theme and "shape.fill(DDPalette.glassFrost)" in theme)
ck("浅雾面数值", "glassFrost = dyn(rgb(1, 1, 1, 0.34), rgb(0, 0, 0, 0.34))" in theme)
ck("常规玻璃配方", "Glass.regular.interactive(interactive)" in theme)
ck("静态面分档底衬", "glassClearFill" in theme and "glassRegularFill" in theme and "else if effective == .frosted" in theme)
ck("混合分工", "role == .floating ? .clear : .regular" in theme and "enum DDGlassRole" in theme)
ck("圆钮扇形悬浮", theme.count("role: .floating")==4)  # +菜单共用入口
ck("带字面默认常规侧", "var role: DDGlassRole = .readability" in theme)
ck("停采样保留底衬", "停采样时浅磨砂底衬保留" in theme and ".identity" in theme)
ck("设置行在界面区", 'title: "玻璃效果"' in settings and "settings.glassStyle" in settings
   and settings.index('title: "外观"') < settings.index('title: "玻璃效果"') < settings.index('title: "界面模式"'))
ck("分段选择四档", "ForEach(DDGlassStyle.allCases)" in settings and settings.count(".pickerStyle(.segmented)")>=2)
# iOS15分流后 glassEffect 两支（真玻璃/identity）同在 Theme 封装内、#available(iOS26) 包裹，
# 全 App 仍只此一处、Glass.clear/regular 各一处，旧系统走 material 兜底
ck("全App只走一处玻璃", allswift.count("glassEffect(")==2 and theme.count("glassEffect(")==2 and "if #available(iOS 26.0, *)" in theme and allswift.count("Glass.clear.interactive")==1 and allswift.count("Glass.regular.interactive")==1 and "legacyMaterial" in theme)
ck("边缘折射共用", "DDGlassRefractionEdge(shape: shape)" in theme)
ck("选中功能色保留", "tintOverlay.opacity(0.22)" in theme)
ck("无新按钮入口", "settings.glassStyle" in settings and "DYSettingsButton" in settings)
print(f"\n{17-len(fails)}/17 passed" if not fails else f"\nFAILED {fails}")
sys.exit(1 if fails else 0)
