#!/usr/bin/env python3
"""顶部频道行去重影回归（洋洋 2026-12-22 截图反馈）：
搜索胶囊实色单描边、频道切换瞬时无交叉动画；消息页搜索瞬时改动保留。"""
import pathlib
ROOT = pathlib.Path(__file__).resolve().parents[1]
home = (ROOT / 'dou-yixia/DDHomeLayouts.swift').read_text()
msgs = (ROOT / 'dou-yixia/DouyinMessages.swift').read_text()
checks = []
def ck(name, cond):
    checks.append((name, bool(cond)))

tabs = home[home.index('private var homeSectionTabs'):home.index('@ViewBuilder\n    private var ncatHome')]
# 搜索胶囊：实色 + 单层 1pt 描边，无玻璃/折射/阴影
ck('搜索胶囊实色底', 'Capsule().fill(DDPalette.card)' in tabs)
ck('搜索胶囊单层描边', 'Capsule().stroke(DDPalette.glassStroke, lineWidth: 1)' in tabs)
ck('搜索胶囊无液态玻璃', '.ddLiquidGlassCapsule(' not in tabs and '.glassEffect(' not in tabs
   and 'DDGlassRefractionEdge(' not in tabs)
ck('搜索胶囊无阴影', '.shadow(' not in tabs)
ck('点搜索跳搜索页保留', 'DYSearchSession()' in tabs and 'douyin.home.searchBox' in tabs)
# 频道行：四频道 + 同高 + 零动画
ck('四频道按allCases', 'ForEach(DDHomeSection.allCases' in tabs)
ck('页签行同高44', '.frame(height: 44)' in tabs)
ck('页签行零动画', '.animation(nil, value: homeSection)' in tabs)
ck('页签行无弹簧', '.animation(.spring' not in tabs and 'withAnimation' not in tabs)
ck('三布局共用页签行', home.count('homeSectionTabs') == 3)
# 切换函数：禁用动画瞬时切换
sel = home[home.index('private func selectHomeSection'):home.index('/// 切到某频道时若还没数据')]
ck('切换禁用动画', 'tx.disablesAnimations = true' in sel and 'withTransaction(tx)' in sel)
ck('切换无withAnimation', 'withAnimation' not in sel)
ck('再点刷新保留', 'if section == homeSection' in sel and 'await refresh()' in sel)
# 消息页搜索瞬时无重影保留
ck('消息页实色单描边保留', 'Capsule().fill(DDPalette.card)' in msgs
   and 'Capsule().stroke(DDPalette.glassStroke, lineWidth: 1)' in msgs)
ck('消息页identity保留', msgs.count('.transition(.identity)') >= 2)

failed = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(('PASS ' if ok else 'FAIL ') + n)
assert not failed, failed
print(f'top channel no-ghost {len(checks)}/{len(checks)} ok')
