#!/usr/bin/env python3
"""第十四轮追加断言：下方功能栏默认隐藏、底部边缘上滑唤出、自动/下滑/点选隐藏、搜索保留、聊天不挂手势条。"""
import pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
def read(p): return (root / p).read_text()
checks = []
def ck(name, cond): checks.append((name, cond))

dock = read("dou-yixia/DYNavigationDock.swift")
ck("reveal default hidden", "final class DYBottomBarReveal" in dock and "private(set) var shown = false" in dock)
ck("auto hide 3.5s", "autoHideDelay: Duration = .seconds(3.5)" in dock and "scheduleHide()" in dock)
ck("spring float in", "spring(response: 0.5, dampingFraction: 0.78)" in dock)
ck("capsule slides down hidden", "offset(y: shown ? 0 : 96)" in dock and "allowsHitTesting(shown)" in dock)
ck("item stagger", "DYBottomBarItemReveal" in dock and "Double(index) * 0.05" in dock)
ck("edge strip 64 swipe up reveal onChanged", "DYBottomEdgeRevealArea" in dock and "static let height: CGFloat = 64" in dock
   and "static let threshold: CGFloat = 14" in dock and "value.translation.height < -Self.threshold" in dock
   and "DYBottomBarReveal.shared.reveal()" in dock and ".simultaneousGesture(" in dock)  # 第二十轮：不再吃横向进度条拖动
ck("edge swipe down hide", "value.translation.height > Self.threshold" in dock)
ck("grabber indicator tap reveal", "douyin.bottomBar.grabber" in dock and "Capsule()" in dock)
ck("root simultaneous swipe fallback", "struct DYBottomRevealSwipe" in dock
   and "simultaneousGesture(" in dock and "static let startZone: CGFloat = 48" in dock
   and "value.translation.height < -26" in dock)
ck("capsule swipe down hide", "value.translation.height > 30" in dock)
ck("classic capsule reveal modifier", dock.count("DYBottomBarCapsuleReveal(shown: barShown)") == 1)
ck("classic select hides", dock.count("DYBottomBarReveal.shared.hide(); onSelect") == 3
 )
ck("classic search retained no reveal modifier on search",
   "DYDraggableSearchButton(storageKey: DYFloatingSearch.homeKey" in dock)
ck("host edge area not in immersive", "if !immersive {\n                    DYBottomEdgeRevealArea" in dock)
ck("context menu pokes timer", "more().onAppear { DYBottomBarReveal.shared.poke() }" in dock)

home = read("dou-yixia/DDHomeLayouts.swift")
ck("card edge area gated by chat", "if !hidesBottomBar {\n                DYBottomEdgeRevealArea" in home)
ck("card chat open force hide", "if hidden { DYBottomBarReveal.shared.hide() }" in home)
ck("card capsule reveal modifier", "DYBottomBarCapsuleReveal(shown: barShown)" in home)
ck("card select hides", "private func selectMainTab(_ tab: DYMainTab) {\n        DYBottomBarReveal.shared.hide()" in home)
ck("card items stagger index", home.count("index: ") >= 4 and "DYBottomBarItemReveal(index: index" in home)
ck("card search retained", "DYDraggableSearchButton(storageKey: DYFloatingSearch.homeKey, diameter: 62," in home)

feed = read("dou-yixia/DouyinFeedView.swift")
ck("classic tab change hides", ".onChange(of: mainTab) { old, selected in\n            DYBottomBarReveal.shared.hide()" in feed)
ck("card root swipe fallback gated by chat", "DYBottomRevealSwipe(enabled: !hidesBottomBar)" in home)
ck("classic root swipe fallback gated", "DYBottomRevealSwipe(enabled: !(cleanScreen && mainTab == .home)" in feed
   and "!DYClassicBarState.shared.hidden.contains(mainTab)" in feed)

ck("paging swipe does not summon bar", dock.count("!DDScrollGate.shared.paging") == 2)
ck("layout menu holds bar", "func hold()" in dock and "holdCount == 0" in dock)

ck("bottom items full-height hit area", dock.count("maxHeight: .infinity") >= 1 and home.count("maxHeight: .infinity") >= 2)
ck("layout menu second tap retracts", "if open { open = false }" in home and "lastDismissedAt" in home)
ck("messages fan tap not swallowed by hold", "holdDuration: 0.18, tapThroughScrub: true" in read("dou-yixia/DouyinMessages.swift")
   and "tapThroughScrub" in dock and "< 0.35" in dock)
failed = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(("PASS " if ok else "FAIL ") + n)
sys.exit(1 if failed else 0)
