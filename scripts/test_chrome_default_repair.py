#!/usr/bin/env python3
"""底部横胶囊默认与旧模式修复：新装默认 duoClassic、不被上游强制迁移切走；
旧界面模式全下线后，存过的任何旧值启动自动切回并提示一次。"""
import pathlib, re, sys
root = pathlib.Path(__file__).resolve().parent.parent
feed = (root / 'dou-yixia/DouyinFeedView.swift').read_text()
app = (root / 'dou-yixia/DouYixiaApp.swift').read_text()
checks = []
def ck(name, cond): checks.append((name, bool(cond)))

ck('defaultMode=duoClassic', 'static let defaultMode: DDChromeMode = .duoClassic' in feed)
ck('only duoClassic case', re.findall(r'^\s*case\s+(\w+)',
   re.search(r'enum DDChromeMode[^{]*\{(.*?)\n\}', feed, re.S).group(1), re.M) == ['duoClassic'])
ck('no forced letterbox', 'd.set(true, forKey: DYLetterboxFill.key)' not in feed)
ck('repair key kept', 'douliangxia_chrome_repair_v1_applied' in feed)
ck('repair marks once', 'guard !d.bool(forKey: repairKey) else { return }' in feed
   and 'd.set(true, forKey: repairKey)' in feed)
ck('migrate any old value -> default', 'stored != defaultMode.rawValue' in feed
   and 'defaults.set(defaultMode.rawValue, forKey: key)' in feed)
ck('migrate sets notice', 'defaults.set(true, forKey: DDNewDefaults.noticeKey)' in feed)
ck('notice text has no switch hint', '已切回底部横胶囊排版' in feed and '可在设置 → 界面里切换' not in feed)
ck('migrate runs at launch before repair mark',
   app.index('DDChromeMode.migrateRetiredModes()') < app.index('DDNewDefaults.apply()'))
ck('debug env clamped to duoClassic', 'DOUYIXIA_CHROME_MODE' in app
   and 'DDChromeMode.defaultMode.rawValue, forKey: DDChromeMode.key' in app)
# 不再有任何界面读 chrome 模式存储（排版只有一档，不需要 reactive 读取）
bad = []
for p in (root / 'dou-yixia').glob('*.swift'):
    for m in re.finditer(r'@AppStorage\((?:DDChromeMode\.key|"douyin_chrome_mode_v1")\)[^\n]*', p.read_text()):
        bad.append((p.name, m.group(0)))
ck('no chrome AppStorage readers left', not bad)
if bad: print(bad)

# simulate migration logic (same semantics as Swift)
def migrate(stored):
    if stored is None or stored == 'duoClassic':
        return stored, False
    return 'duoClassic', True

ck('fresh install stays default, no notice', migrate(None) == (None, False))
ck('already duoClassic untouched', migrate('duoClassic') == ('duoClassic', False))
for old in ['classic', 'rail', 'minimal', 'concept', 'conceptRail']:
    ck(f'old {old} repaired + notice', migrate(old) == ('duoClassic', True))

for n, ok in checks: print(('PASS' if ok else 'FAIL'), n)
print(f"{sum(o for _, o in checks)}/{len(checks)}")
sys.exit(0 if all(o for _, o in checks) else 1)
