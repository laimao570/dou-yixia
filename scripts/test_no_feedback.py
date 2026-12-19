#!/usr/bin/env python3
"""设置反馈入口及反馈中心代码已删除。"""
import pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
checks = []
def check(name, ok): checks.append((name, ok))
for f in ["FCFeedback.swift","FCFeedbackApp.swift","FCDeviceNames.swift","FCVideoCompressor.swift"]:
    check(f"{f} 已删", not (root/"dou-yixia"/f).exists())
settings = (root/"dou-yixia/DYSettingsScreen.swift").read_text()
app = (root/"dou-yixia/DouYixiaApp.swift").read_text()
pbx = (root/"dou-yixia.xcodeproj/project.pbxproj").read_text()
for token in ["问题反馈","我的反馈","FCFeedback","settings.feedback","settings.myFeedback"]:
    check(f"设置无 {token}", token not in settings)
check("分组改通知", 'DDGlassSection(title: "通知")' in settings)
check("通知入口保留", "ODNoticesScreen" in settings)
check("App 无反馈刷新", "FCFeedback" not in app)
check("工程无 FC 引用", all(x not in pbx for x in ["FCFeedback","FCDeviceNames","FCVideoCompressor"]))
failed=[n for n,ok in checks if not ok]
print(f"{len(checks)-len(failed)}/{len(checks)} 通过")
for n in failed: print("FAIL",n)
sys.exit(1 if failed else 0)
