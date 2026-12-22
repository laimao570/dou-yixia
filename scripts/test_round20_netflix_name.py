import pathlib,sys
r=pathlib.Path(__file__).resolve().parent.parent
def read(p): return (r/p).read_text()
fails=[]
def chk(name,cond):
    print(("PASS " if cond else "FAIL ")+name)
    if not cond: fails.append(name)
lay=read('dou-yixia/DDHomeLayouts.swift'); setg=read('dou-yixia/DYSettingsScreen.swift'); readme=read('README.md')
chk("模式菜单标题 Netflix", 'case .douyin: "Netflix"' in lay)
chk("存储键已改名/case 不变", 'case douyin, bilibili, youtube' in lay and 'douliangxia_home_layout_v1' in lay)
chk("设置副标题同步", '默认 Netflix' in setg and '固定 Netflix 模式' in setg)
chk("README 当前布局表述同步", '**Netflix（默认）**' in readme and '| Netflix | Bilibili | YouTube |' in readme)
chk("数据仍抖音（登录表述未改）", '登录抖音' in readme)
sys.exit(1 if fails else 0)
