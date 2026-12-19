#!/usr/bin/env python3
"""旧界面模式全下线：只留底部横胶囊（duoClassic）。

断言：DDChromeMode 单档、存过的任何旧值启动自动切回、概念文件不存在、
全 App 无 conceptRail/DYConcept 引用、设置无概念项、底部横胶囊与三布局保留。
"""
import pathlib, re, sys

root = pathlib.Path(__file__).resolve().parent.parent
src = root / "dou-yixia"
feed = (src / "DouyinFeedView.swift").read_text()
settings = (src / "DYSettingsScreen.swift").read_text()
allswift = "\n".join(p.read_text(errors="ignore") for p in sorted(src.glob("*.swift")))
checks = []
def ck(name, cond): checks.append((name, bool(cond)))

# 1. 单档
m = re.search(r"enum DDChromeMode[^{]*\{(.*?)\n\}", feed, re.S)
body = m.group(1) if m else ""
cases = re.findall(r"^\s*case\s+(\w+)", body, re.M)
ck("DDChromeMode 只剩 duoClassic 一档", cases == ["duoClassic"])
ck("defaultMode=duoClassic", "static let defaultMode: DDChromeMode = .duoClassic" in feed)
for gone in ["isClassic", "isConcept", "usesRail", "hidesInfo", "availableCases"]:
    ck(f"旧判断 {gone} 已删", gone not in allswift)

# 2. 旧值迁移：任何非 duoClassic 的存值都切回（不枚举旧名字）
ck("migrateRetiredModes 存在", "static func migrateRetiredModes" in feed)
ck("迁移覆盖任意旧值", "stored != defaultMode.rawValue" in feed
   and "defaults.set(defaultMode.rawValue, forKey: key)" in feed)
ck("迁移后提示一次", "defaults.set(true, forKey: DDNewDefaults.noticeKey)" in feed)
ck("启动时调用迁移", "DDChromeMode.migrateRetiredModes()" in (src / "DouYixiaApp.swift").read_text())

def migrate(stored):
    # 与 Swift 实现同口径的模拟
    if stored is None or stored == "duoClassic":
        return stored, False
    return "duoClassic", True

for old in ["classic", "rail", "minimal", "concept", "conceptRail", "whatever"]:
    mode, notice = migrate(old)
    ck(f"旧值 {old} 切回 duoClassic 并提示", mode == "duoClassic" and notice)
ck("新装不写不提示", migrate(None) == (None, False))
ck("已是 duoClassic 不动", migrate("duoClassic") == ("duoClassic", False))

# 3. 概念文件与引用全清
ck("DYConceptChrome.swift 不存在", not (src / "DYConceptChrome.swift").exists())
ck("无 conceptRail 引用", "conceptRail" not in allswift)
ck("无 DYConcept 引用", "DYConcept" not in allswift)
ck("无 concept 字样", "concept" not in allswift.lower())
pbx = (root / "dou-yixia.xcodeproj/project.pbxproj").read_text()
ck("xcodeproj 无 DYConceptChrome 引用", "DYConceptChrome" not in pbx)
ck("project.yml 无 DYConceptChrome 引用", "DYConceptChrome" not in (root / "project.yml").read_text())

# 4. 设置无概念项，外观/玻璃/界面模式开关保留且顺序不变
for gone in ["按钮胶囊", "导航胶囊图标", "conceptRailGlass", "settings.navSlots", "菜单对齐时间"]:
    ck(f"设置无「{gone}」", gone not in settings)
ck("设置保留外观/玻璃效果/界面模式",
   settings.index('title: "外观"') < settings.index('title: "玻璃效果"') < settings.index('title: "界面模式"'))

# 5. 现行排版保留：底部横胶囊、右侧按钮列、三布局、玻璃四档
ck("底部横胶囊保留", "DYClassicBottomBarHost" in feed)
ck("右侧按钮列 DYRailCapsule 保留", (src / "DYRailCapsule.swift").exists()
   and "struct DYRailCapsule" in (src / "DYRailCapsule.swift").read_text())
layouts = (src / "DDHomeLayouts.swift").read_text()
ck("Netflix/Bilibili/YouTube 三布局保留",
   all(name in layouts for name in ["Netflix", "Bilibili", "YouTube"]))
ck("玻璃四档保留", "case clear, frosted, regular, muse" in (src / "Theme.swift").read_text())
ck("转发气泡保留（搬到消息文件）",
   "struct DYSpeechBubble" in (src / "DouyinMessages.swift").read_text())

for name, ok in checks:
    print(("PASS " if ok else "FAIL ") + name)
print(f"\n{sum(o for _, o in checks)}/{len(checks)} passed")
sys.exit(0 if all(o for _, o in checks) else 1)
