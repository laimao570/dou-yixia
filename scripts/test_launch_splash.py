#!/usr/bin/env python3
"""开屏动画自检：图标名称与项目对齐、只抖一下、点按跳过、冷启动一次、首页底下加载。"""
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
splash = (ROOT / "dou-yixia/DDLaunchSplash.swift").read_text()
app = (ROOT / "dou-yixia/DouYixiaApp.swift").read_text()
project = (ROOT / "project.yml").read_text()
launch_icon = ROOT / "dou-yixia/Assets.xcassets/LaunchIcon.imageset/icon.png"
launch_contents = ROOT / "dou-yixia/Assets.xcassets/LaunchIcon.imageset/Contents.json"
app_icon = ROOT / "dou-yixia/Assets.xcassets/AppIcon.appiconset/icon-1024.png"

checks = [
    ("主文字与项目名一致 dou一下",
     'Text("dou一下")' in splash and 'Text("抖一下")' not in splash
     and "INFOPLIST_KEY_CFBundleDisplayName: dou一下" in project),
    ("副文字项目标语", 'Text("刷抖音也有很多种方式")' in splash and "记录美好生活" not in splash and "真的就抖一下吗" not in splash),
    ("无障碍名称 dou一下", '.accessibilityLabel("dou一下，刷抖音也有很多种方式")' in splash),
    ("蓝底与 AppIcon 同色", "brandBlue.ignoresSafeArea()" in splash and "#1A6EE0" in splash
     and "Color.black" not in splash),
    ("用项目图标原图资源", 'Image("LaunchIcon")' in splash and launch_icon.exists()
     and launch_contents.exists() and app_icon.exists()),
    ("不再用系统音符青红冒充", "music.note" not in splash and "cyan" not in splash
     and "#25F4EE" not in splash and "#FE2C55" not in splash),
    ("图标正常比例", ".scaledToFit()" in splash and ".frame(width: 168, height: 168)" in splash),
    ("图标文字同中轴全屏居中",
     "VStack(alignment: .center, spacing: 30)" in splash
     and "VStack(alignment: .center, spacing: 12)" in splash
     and ".frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)" in splash
     and ".ignoresSafeArea()" in splash),
    ("tracking 末字间距补回居中",
     ".offset(x: 1)" in splash and ".offset(x: 1.5)" in splash
     and splash.count(".multilineTextAlignment(.center)") == 2),
    ("只抖一组衰减横移", "[-7, 6, -4, 2, 0]" in splash and "repeat" not in splash.lower()),
    ("点按跳过", ".onTapGesture { finish() }" in splash),
    ("减弱动态不抖", "accessibilityReduceMotion" in splash and "if !reduceMotion" in splash),
    ("探针与本地视频不播", "DOUYIXIA_" in splash and "LocalVideoLaunch.target" in splash),
    ("根视图冷启动一次", "@State private var showLaunchSplash = DDLaunchSplash.shouldShow" in app),
    ("开屏盖在首页之上", "DDLaunchSplash { showLaunchSplash = false }" in app and ".zIndex(10)" in app),
    ("首页仍照常创建", "DouyinFeedScreen()" in app),
    ("播完移除不挡触摸", "onFinish()" in splash and "showLaunchSplash = false" in app),
]

failed = [name for name, ok in checks if not ok]
for name, ok in checks:
    print(("PASS " if ok else "FAIL ") + name)
raise SystemExit(1 if failed else 0)
