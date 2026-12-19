import pathlib,sys
t=pathlib.Path('DouDuo/Theme.swift').read_text()
checks=[('backing clear','rgb(1, 1, 1, 0.55)' in t and 'glassHalo' not in t),('tint low','rgb(1, 1, 1, 0.06)' in t),('glass clear','Glass.clear' in t and '.clear.tint' in t),('stroke highlight','glassHighlight' in t and 'glassStroke' in t),('fg contrast','foregroundStyle(DDPalette.textPrimary)' in t)]
for n,ok in checks: print(('PASS' if ok else 'FAIL'),n)
sys.exit(0 if all(x[1] for x in checks) else 1)
