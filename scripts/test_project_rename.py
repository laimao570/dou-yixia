#!/usr/bin/env python3
"""工程改名自查：DouDuo.xcodeproj/目录/target/scheme -> dou-liangxia。"""
import json, pathlib, re, sys
R = pathlib.Path(__file__).resolve().parent.parent
checks = []
def ck(name, cond): checks.append((name, bool(cond)))
ck('工程目录 dou-yixia.xcodeproj 存在', (R/'dou-yixia.xcodeproj/project.pbxproj').is_file())
ck('旧工程 DouDuo.xcodeproj 不存在', not (R/'DouDuo.xcodeproj').exists())
ck('源码目录 dou-liangxia 存在', (R/'dou-yixia/DouYixiaApp.swift').is_file())
ck('旧目录 DouDuo 不存在', not (R/'DouDuo').exists())
ck('测试目录改名', (R/'dou-yixiaTests').is_dir() and (R/'dou-yixiaUITests/dou-yixiaUITests.swift').is_file())
ck('scheme 改名', (R/'dou-yixia.xcodeproj/xcshareddata/xcschemes/dou-liangxia.xcscheme').is_file())
y = (R/'project.yml').read_text()
ck('project.yml name/target/scheme', 'name: dou-liangxia' in y and '\n  dou-liangxia:\n' in y and 'PRODUCT_NAME: dou-liangxia' in y)
ck('project.yml 无旧名', 'DouDuo' not in y)
w = (R/'.github/workflows/build-unsigned.yml').read_text()
ck('workflow 工程/scheme/app', '-project dou-yixia.xcodeproj' in w and '-scheme dou-liangxia' in w and 'dou-liangxia.app' in w and 'DouDuo' not in w)
r = (R/'README.md').read_text()
ck('README open 新工程', 'open dou-yixia.xcodeproj' in r and 'DouDuo.xcodeproj' not in r)
ck('README 致谢 DouDuo 参考保留', '81199000/DouDuo' in r)
for f in ['docs/source/dou-liangxia.json','docs/source/dou-liangxia-github.json']:
    d = json.loads((R/f).read_text())
    ck(f+' 图标路径新目录', '/main/dou-yixia/Assets.xcassets/' in json.dumps(d) and 'main/DouDuo/' not in json.dumps(d))
p = (R/'dou-yixia.xcodeproj/project.pbxproj').read_text()
ck('pbxproj 无旧工程名', 'DouDuo.xcodeproj' not in p and 'DouDuo.app' not in p and 'dou-liangxia.app' in p)
bad = []
for base in ['scripts','docs']:
    for f in pathlib.Path(R/base).rglob('*'):
        if f.is_file() and '__pycache__' not in f.parts and f.name != 'test_project_rename.py':
            try: t = f.read_text(encoding='utf-8')
            except Exception: continue
            if 'DouDuo/' in t or '"DouDuo"' in t and 'scripts' in str(f): bad.append(str(f))
ck('脚本/docs 无旧路径引用', not bad)
if bad: print('残留:', bad)
failed = [n for n,ok in checks if not ok]
for n,ok in checks: print(('PASS' if ok else 'FAIL'), n)
print(f'{len(checks)-len(failed)}/{len(checks)}')
sys.exit(1 if failed else 0)
