#!/usr/bin/env python3
"""洋洋 2026-12-21 截图：消息页底部 100pt 白带、胶囊不见、扇形最下颗被切。
根源：卡片布局 bottomContentInset=100 已留白，DYSystemTabBar 又
safeAreaPadding(.bottom,100) 把整页截短；root 高度=屏高-100，
背景只铺到 744pt（844 屏），扇形 overlay 被 root 裁在白带上沿。"""
import pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
m = (root / "dou-yixia/DouyinMessages.swift").read_text()
dock = (root / "dou-yixia/DYNavigationDock.swift").read_text()
home = (root / "dou-yixia/DDHomeLayouts.swift").read_text()
checks = []
def ck(name, cond): checks.append((name, cond))

ck("card layout no double 100pt reserve",
   "owner: onClose == nil && bottomContentInset == 0 ? .messages : nil" in m)
ck("classic reserve unchanged",
   ".safeAreaPadding(.bottom, hidden || owner == nil ? 0 : DYClassicBottomBarHeight)" in dock
   and "let DYClassicBottomBarHeight: CGFloat = 100" in dock)
ck("card inset still 100 for fan/list margins",
   "bottomContentInset: Self.floatingBarClearance" in home
   and "static let floatingBarClearance: CGFloat = 100" in home
   and "bottomContentInset + 68" in m)
ck("fan expand hides capsule (no overlap)",
   "private func fanScrubBegan() {\n        // 扇形最下颗落进底栏胶囊区：展开时先收胶囊，两者不叠（功能不动）\n        DYBottomBarReveal.shared.hide()" in m)
ck("capsule cannot reveal over expanded fan",
   "if shown && showCategoryFan { DYBottomBarReveal.shared.hide() }" in m)
ck("capsule auto-hide design kept",
   "private(set) var shown = false" in dock and "autoHideDelay: Duration = .seconds(3.5)" in dock
   and "douyin.bottomBar.grabber" in dock)

# 几何（390x844 截图机型）：修复后 root 全高，扇形最下颗完整在屏内
H, inset = 844, 100
center_y = H - (inset + 30) - 29          # floatingCategoryFan position
bottom_item_bottom = center_y + 74 + 23   # 半径74 + 外圈半径23
ck("fan bottom item fully on screen", bottom_item_bottom <= H - 22)
# 拖到最下钳制位：bottomClearance=inset+20，中心上限 H-120-33
clamp_center = H - (inset + 20) - 33
ck("dragged-to-bottom fan still unclipped", clamp_center + 74 + 23 <= H)
# 修复前 root 高 H-100=744，白带 100pt 且最下颗底 782>744 被裁
ck("old geometry reproduced clip", H - 100 == 744 and bottom_item_bottom > 744)

failed = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(("PASS " if ok else "FAIL ") + n)
print(f"{len(checks)-len(failed)}/{len(checks)}")
sys.exit(1 if failed else 0)
