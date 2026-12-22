#!/usr/bin/env python3
"""混合玻璃全场景卡顿修复：真采样预算只给 hero 面，其余静态零采样。"""
import pathlib,sys
root=pathlib.Path(__file__).resolve().parent.parent
theme=(root/"maodou/Theme.swift").read_text()
fails=[]
def ck(n,c):
    print(("PASS " if c else "FAIL ")+n)
    if not c: fails.append(n)
ck("hero预算开关", "var hero: Bool = false" in theme)
ck("只有hero真采样", "let on = hero && sampling" in theme)
ck("底部胶囊hero", "hero: true" in theme)
ck("扇形展开也静态(轻哩收紧)", "hero: expanded" not in theme and theme.count("hero: true")==1)
ck("静态面分档底衬", all(x in theme for x in ["glassClearFill","glassRegularFill","glassFrost"]))
ck("透明档底衬加深保通透", "glassClearFill = dyn(rgb(1, 1, 1, 0.26), rgb(0, 0, 0, 0.26))" in theme)
ck("常规档雾面更实", "glassRegularFill = dyn(rgb(1, 1, 1, 0.58)" in theme)
ck("阴影只给hero", theme.count(".shadow(color: .black.opacity(hero ? 0.14 : 0), radius: hero ? 8 : 0, y: hero ? 3 : 0)")==1 and "hero ? 0.14 : 0" in theme)
ck("中央形态缓存", "final class DDGlassStyleStore" in theme and "DDGlassStyleStore.shared.style" in theme)
ck("无逐颗AppStorage", "@AppStorage(DDGlassStyle.key)" not in theme)
ck("滑动闸只惊动hero", "hero ? DDScrollGate.shared.paging : false" in theme)
ck("混合分工不变", "role == .floating ? .clear : .regular" in theme)
ck("全App一处glassEffect", theme.count(".glassEffect(")==1)
print(f"\n{13-len(fails)}/13 passed" if not fails else f"\nFAILED {fails}")
sys.exit(1 if fails else 0)
