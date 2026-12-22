import pathlib,sys
r=pathlib.Path(__file__).resolve().parent.parent
def read(p): return (r/p).read_text()
fails=[]
def chk(name,cond):
    print(("PASS " if cond else "FAIL ")+name)
    if not cond: fails.append(name)
lay=read('dou-yixia/DDHomeLayouts.swift'); readme=read('README.md')
chk("模式菜单标题 Bilibili", 'case .bilibili: "Bilibili"' in lay)
chk("三布局名全英文", 'case .douyin: "Netflix"' in lay and 'case .youtube: "YouTube"' in lay)
chk("存储键已改名/case 不变", 'case douyin, bilibili, youtube' in lay and 'douliangxia_home_layout_v1' in lay)
chk("README 当前布局表述同步", '**Bilibili**' in readme and '| Netflix | Bilibili | YouTube |' in readme and 'Netflix / Bilibili / YouTube' in readme)
chk("README 历史条目保留", '哔哩哔哩 / YouTube点卡' in readme)
sys.exit(1 if fails else 0)
