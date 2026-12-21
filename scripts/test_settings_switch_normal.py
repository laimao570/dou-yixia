import pathlib,sys
root=pathlib.Path(__file__).resolve().parent.parent
s=(root/'dou-yixia/DYSettingsScreen.swift').read_text()
checks=[
 ('modifier defined','func ddNormalSwitch()' in s),
 ('fixedSize','.fixedSize(horizontal: true, vertical: true)' in s),
 ('51x31','.frame(width: 51, height: 31, alignment: .center)' in s),
 ('frame before fixedSize', s.index('.frame(width: 51') < s.index('.fixedSize(horizontal: true')),
 ('switch style','.toggleStyle(.switch)' in s),
 ('all settings toggles',s.count('.ddNormalSwitch()')>=4),
 ('streak','ddNormalSwitch()' in (root/'dou-yixia/DYStreakSettings.swift').read_text()),
 ('group','ddNormalSwitch()' in (root/'dou-yixia/DYGroupInfoScreen.swift').read_text()),
]
for n,ok in checks: print(('PASS' if ok else 'FAIL'),n)
sys.exit(0 if all(x[1] for x in checks) else 1)
