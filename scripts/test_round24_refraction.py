import pathlib,sys
t=pathlib.Path('DouDuo/Theme.swift').read_text()
edge=t[t.index('struct DDGlassRefractionEdge'):t.index('extension View {',t.index('struct DDGlassRefractionEdge'))]
checks=[
 ("真玻璃clear采样","Glass.clear" in t and ".clear.tint(DDPalette.glassTint)" in t),
 ("折射边缘组件","DDGlassRefractionEdge<S: Shape>" in t),
 ("三处共用",t.count("DDGlassRefractionEdge(shape:")>=3),
 ("周界角向折射带","AngularGradient" in edge and "lineWidth: 6" in edge),
 ("顶部内高光","glassEdgeLight" in edge and "offset(y: 1.2)" in edge),
 ("底部内阴影","glassEdgeShade" in edge and "offset(y: -1.3)" in edge),
 ("内影裁进形状",edge.count("mask { shape.fill(Color.white) }")==4),
 ("明暗自适应","glassEdgeLight = dyn" in t and "glassEdgeShade = dyn" in t and "glassRefraction = dyn" in t),
 ("边缘不挡触摸","allowsHitTesting(false)" in edge),
 ("无blur糊字无离屏",".blur(" not in edge and "glassHalo" not in t),
 ("内容层无新增shadow",t.count(".shadow(")==3),
 ("无私有API",all(x not in t for x in ["_Glass","CAFilter","backdrop","NSClassFromString"])),
 ("中心零叠加口径","中心零叠加" in t and "shape.fill(DDPalette.glassBacking)" in t),
]
for n,ok in checks: print(('PASS' if ok else 'FAIL'),n)
print(f"{sum(ok for _,ok in checks)}/{len(checks)}")
sys.exit(0 if all(ok for _,ok in checks) else 1)
