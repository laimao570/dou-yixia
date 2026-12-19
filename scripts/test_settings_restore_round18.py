#!/usr/bin/env python3
"""第十八轮设置恢复 + 第二十一轮追加：胶囊去设置四项居中，右上齿轮进设置。"""
import pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
settings = (root/"dou-yixia/DYSettingsScreen.swift").read_text()
extras = (root/"dou-yixia/DouyinExtras.swift").read_text()
home = (root/"dou-yixia/DDHomeLayouts.swift").read_text()
dock = (root/"dou-yixia/DYNavigationDock.swift").read_text()
feed = (root/"dou-yixia/DouyinFeedView.swift").read_text()
checks = []
def chk(name, cond): checks.append((name, bool(cond)))
for item in ["外观","界面模式","Wi-Fi 清晰度","蜂窝数据清晰度","黑边填充","省电帧率",
             "打开时默认静音","弹幕","弹幕密度","离开应用时自动画中画","双指手势","按关键词屏蔽视频",
             "智能推荐","应用内私信通知","自动续火花","离线视频","储存空间","问题反馈","关于 dou一下"]:
    chk(f"设置项 {item}", item in settings)
for grp in ["界面","清晰度","播放","手势","推荐","私信","存储","反馈与通知","关于"]:
    chk(f"分组 {grp}", f'DDGlassSection(title: "{grp}"' in settings)
chk("界面模式开关语义保留", "layoutSwitchEnabled" in settings and "固定 Netflix" in settings)
chk("无延迟分区", "deferredReady" not in settings)
chk("我的整行入口已撤", "douyin.mine.settings.row" not in extras and "外观、界面模式、清晰度、播放、弹幕…" not in extras)
for name, src, fn in [("卡片主页", home, "bottomTab"), ("经典底栏", dock, "item")]:
    titles = [src.index(f'{fn}("{t}"') for t in ["首页","消息","发现","我的"]]
    chk(f"{name}胶囊顺序 首页/消息/发现/我的", titles == sorted(titles))
    chk(f"{name}胶囊四项居中 maxWidth288", "frame(maxWidth: 288)" in src and "ZStack(alignment: .bottom)" in src)
    chk(f"{name}胶囊无设置项", "douyin.bottomBar.settings" not in src)
chk("右上角齿轮保留", "douyin.mine.settings\"" in extras)
for f in ["dou-yixia/DYSettingsScreen.swift","dou-yixia/DouYixiaApp.swift","dou-yixia/DDAppearanceProbe.swift"]:
    chk(f"{f} 外观默认跟随系统", "DDAppearance.system.rawValue" in (root/f).read_text())
failed=[n for n,ok in checks if not ok]
print(f"{len(checks)-len(failed)}/{len(checks)} 通过")
for n in failed: print("FAIL",n)
sys.exit(1 if failed else 0)
