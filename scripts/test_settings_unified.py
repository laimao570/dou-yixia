#!/usr/bin/env python3
"""设置页排布统一 + 防卡顿：统一度量、行组件自带存储、滑杆松手才写。"""
import pathlib, sys
R = pathlib.Path(__file__).resolve().parent.parent / "dou-yixia"
s = (R / "DYSettingsScreen.swift").read_text()
streak = (R / "DYStreakSettings.swift").read_text()
fails = []
def check(ok, msg):
    print(("PASS " if ok else "FAIL ") + msg)
    if not ok: fails.append(msg)

check("enum DDSettingsMetrics" in s and "rowMinHeight: CGFloat = 52" in s, "统一度量：行高 52")
check(s.count("DDSettingsMetrics.sectionSpacing") >= 2 and "spacing: 14" not in s, "主页/关于分组间距统一")
check("frame(width: 192)" not in s and "frame(width: 216)" not in s
      and s.count("DDSettingSegmentedRow(") == 2, "分段控件整行，不挤标题")
check("struct DDSettingToggleRow" in s and s.count("DDSettingToggleRow(") >= 10, "开关行自带存储、只重绘本行")
check("struct DDSettingPickerRow" in s and s.count("DDSettingPickerRow(") == 4, "选择行自带存储（清晰度×2+兜底内核+Anime4K；弹幕密度是 Int 版）")
check("onEditingChanged" in s and "if !editing { stored = draft }" in s
      and "Slider(value: $danmaku" not in s, "滑杆拖动不写存储，松手才落盘")
check("@ObservedObject private var notices" in s and "DDSettingsNoticesRow" in s
      and s.count("ODNoticeStore.shared") == 1, "未读订阅只在本行")
check("DDSettingsStorageRow" in s and "settingsCacheBytes" in s
      and s.count("settingsCacheBytes") == 1, "缓存统计只在本行")
main = s[:s.index("/// 下方分区单独推导")]
check(main.count("@AppStorage") <= 8, f"主页本体 @AppStorage 收敛（{main.count('@AppStorage')} 个）")
check('tint: DDSettingTint.orange, title: "自动续火花"' not in s, "私信分组定色统一（红）")
check("List {" not in streak[:streak.index("选多个要续火花")] and "DDGlassSection" in streak
      and "ddSettingsGlassBackdrop" in streak, "续火花页同套玻璃分组")
check("DDDeferredPage" in s and "liuliuya2333/LiLite" in s, "轻哩暂缓移植未动")
print(f"{'全部通过' if not fails else str(len(fails))+' 条失败'}")
sys.exit(1 if fails else 0)
