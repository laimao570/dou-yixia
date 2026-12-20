#!/usr/bin/env python3
"""第二十五轮追加：扇形丝滑优化 + Netflix 联动。"""
import pathlib,sys
root=pathlib.Path(__file__).resolve().parent.parent
theme=(root/"dou-yixia/Theme.swift").read_text(); dock=(root/"dou-yixia/DYNavigationDock.swift").read_text()
home=(root/"dou-yixia/DDHomeLayouts.swift").read_text(); feed=(root/"dou-yixia/DouyinFeedView.swift").read_text(); msgs=(root/"dou-yixia/DouyinMessages.swift").read_text()
edge=theme.split("struct DDGlassRefractionEdge")[1].split("struct DDLiquidGlassModifier")[0]
fails=[]
def ck(n,c):
 print(("PASS " if c else "FAIL ")+n)
 if not c: fails.append(n)
ck("折射边缘零mask", ".mask" not in edge)
ck("折射边缘3层描边", edge.count(".stroke(")==3)
ck("扩散环按需挂载", "if burstOpacity > 0" in dock)
ck("高亮无动态阴影", "highlighted ? 12" not in dock)
ck("高亮同值不重绘四处", all(s in x for s,x in [("if channelFanHighlight != hit",dock),("if homeFanHighlight != hit",home),("if railHighlightIndex != hit",feed),("if fanHighlightIndex != hit",msgs)]))
ck("扇形收起停采样", "sampling: expanded" in theme)
ck("Netflix预览按条身份", 'netflix.preview.\\(selected.id)' in home)
ck("Netflix预览缩放联动", ".scale(scale: 0.96, anchor: .top)" in home)
ck("Netflix选中抬起", "scaleEffect(selected ? 1.04 : 1)" in home)
ck("Netflix其余压暗", "selectedPreviewID == nil || selected ? 1 : 0.72" in home)
ck("Netflix行高弹簧", home.count("value: selectedPreviewID")>=3)
ck("Netflix原标题不滚动", "active: false" in home and "active: selected" not in home)
print(f"\n{12-len(fails)}/12 passed" if not fails else f"\nFAILED {fails}")
sys.exit(1 if fails else 0)
