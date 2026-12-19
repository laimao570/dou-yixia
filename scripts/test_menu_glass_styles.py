import pathlib
root=pathlib.Path(__file__).parent.parent
t=(root/'dou-yixia/Theme.swift').read_text(); m=(root/'dou-yixia/DouyinMessages.swift').read_text(); v=(root/'dou-yixia/DouyinFeedView.swift').read_text()
fan=m[m.index('private var floatingCategoryFan'):m.index('private var friendStrip')]
cluster=v[v.index('DYVideoInteractionCluster'):v.index('enum DYFormat')]
checks=[
 ('sharedEntry','func ddMenuGlassCircle(light: Bool = false)' in t and 'onMedia: true' in t),
 ('videoUsesShared',cluster.count('.ddMenuGlassCircle(light: !expanded)')==1),
 ('msgCenterOuterShared',fan.count('.ddMenuGlassCircle()')==2),
 ('noOldRecipeInMenus','ddLiquidGlassCircle' not in fan and 'ddLiquidGlassCircle' not in cluster and 'black.opacity(0.42)' not in fan),
 ('clearTier','default: // 透明 + 混合悬浮钮' in t and 'Color.black.opacity(0.55)' in t),
 ('frostedTier','case .frosted:' in t and 'Color.black.opacity(0.62)' in t and 'Color.white.opacity(0.05)' in t),
 ('regularTier','case .regular:' in t and 'Color.black.opacity(0.72)' in t and 'Color.white.opacity(0.08)' in t),
 ('museFloatingClear','style == .muse' in t and '(role == .floating ? .clear : .regular)' in t),
 ('whiteInk','onMedia ? Color.white : DDPalette.textPrimary' in t),
 ('clearStrokeWhite','onMedia ? Color.white.opacity(0.68)' in t),
 ('highlightSame','Circle().stroke(DDPalette.accent, lineWidth: 3)' in fan and 'Circle().stroke(DDPalette.accent, lineWidth: 3)' in cluster),
 ('centerStrokeShadow','Circle().stroke(.white.opacity(0.92), lineWidth: 1.5)' in fan),
 ('staticNoSampling','var hero: Bool = false' in t and 'let on = hero && sampling' in t),
]
for n,ok in checks: print(n,ok)
assert all(x for _,x in checks); print(f"{len(checks)}/{len(checks)}")
