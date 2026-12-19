import pathlib,sys
theme=pathlib.Path('DouDuo/Theme.swift').read_text()
layout=pathlib.Path('DouDuo/DouyinDuoLayout.swift').read_text()
rel=pathlib.Path('DouDuo/DouyinRelations.swift').read_text()
def lum(c):
    f=lambda x: x/12.92 if x<=0.03928 else ((x+0.055)/1.055)**2.4
    return .2126*f(c[0])+.7152*f(c[1])+.0722*f(c[2])
def cr(a,b):
    la,lb=lum(a),lum(b); return (max(la,lb)+.05)/(min(la,lb)+.05)
over=lambda fg,a,bg: tuple(a*f+(1-a)*b for f,b in zip(fg,bg))
checks=[
 ("光晕删除","glassHalo" not in theme),
 ("内容层无shadow糊字",theme.count(".shadow(")==3 and "shape.fill(backing)" in theme),
 ("阴影只投形状","Circle().fill(DDPalette.glassBacking)\n                    .shadow" in theme),
 ("底衬提纯0.68","rgb(1, 1, 1, 0.68)" in theme and "0.188, 0.68" in theme),
 ("面板底衬0.88","glassPanelBacking" in theme and "backing: DDPalette.glassPanelBacking" in layout),
 ("描边加清","rgb(0, 0, 0, 0.22)" in theme and "rgb(1, 1, 1, 0.50)" in theme and theme.count("DDGlassRefractionEdge(shape:")>=3),
 ("次字加强","rgb(0.240, 0.240, 0.290)" in theme),
 ("标题字无阴影",".shadow(radius: 3)" not in rel),
 ("浅玻璃压黑主字>=7",cr((.063,.071,.086),over((1,1,1),.68,(0,0,0)))>=7),
 ("浅玻璃压黑次字>=4.5",cr((.24,.24,.29),over((1,1,1),.68,(0,0,0)))>=4.5),
 ("面板压黑主字>=10",cr((.063,.071,.086),over((1,1,1),.88,(0,0,0)))>=10),
 ("深面板压白主字>=10",cr((1,1,1),over((.071,.09,.188),.88,(1,1,1)))>=10),
 ("真玻璃clear保留","Glass.clear" in theme),
]
for n,ok in checks: print(('PASS' if ok else 'FAIL'),n)
print(f"{sum(ok for _,ok in checks)}/{len(checks)}")
sys.exit(0 if all(ok for _,ok in checks) else 1)
