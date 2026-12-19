import pathlib,sys
t=pathlib.Path('dou-yixia/Theme.swift').read_text()
checks=[('no backing','glassBacking' not in t and 'glassHalo' not in t),('no tint','glassTint' not in t),('glass clear','Glass.clear.interactive' in t),('stroke highlight','glassHighlight' in t and 'glassStroke' in t),('fg contrast','foregroundStyle(DDPalette.textPrimary)' in t)]
for n,ok in checks: print(('PASS' if ok else 'FAIL'),n)
sys.exit(0 if all(x[1] for x in checks) else 1)
