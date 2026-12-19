#!/usr/bin/env python3
"""1.2.6 全改名带迁移自检。"""
import pathlib, re, sys
root = pathlib.Path(__file__).resolve().parent.parent
fails = []
def check(name, cond):
    print(("PASS" if cond else "FAIL"), name)
    if not cond: fails.append(name)

src = "\n".join(p.read_text(errors="ignore") for p in (root/"dou-yixia").rglob("*.swift") if p.name != "DDDouYixiaMigration.swift")
check("源码无 douduo_ 存储键", "douduo_" not in src)
check("源码无 DOUDUO_ 环境变量", "DOUDUO_" not in src)
check("坐标空间已改名", "douduo.feed" not in src and "douyixia.feed" in src)
check("钥匙串 service 已改名", "me.rrmm.douduo" not in src and "com.douyixia.accounts" in src)
check("资源名已改名", "FamilyDouDuo" not in src and (root/"dou-yixia/Assets.xcassets/FamilyDouYixia.imageset").exists())
check("反馈 project 已改名", 'project = "dou-yixia"' in src)
check("致谢 DouDuo 参考保留", 'title: "DouDuo"' in src)
mig = (root/"dou-yixia/DDDouYixiaMigration.swift").read_text()
check("迁移覆盖旧键前缀", 'oldKeyPrefix = "douduo_"' in mig and "dictionaryRepresentation" in mig)
check("迁移覆盖旧钥匙串", "me.rrmm.douduo.accounts" in mig and "SecItemCopyMatching" in mig)
app = (root/"dou-yixia/DouYixiaApp.swift").read_text()
check("迁移在 App init 最先跑", app.index("DDDouYixiaMigration.apply()") < app.index("DDChromeMode.migrateRetiredModes()"))
check("软件源新文件存在", (root/"docs/source/douyixia.json").exists() and (root/"docs/source/douyixia-github.json").exists())
check("软件源旧文件已删", not (root/"docs/source/douduo.json").exists())
check("版本 1.2.6/27", "MARKETING_VERSION: 1.2.6" in (root/"project.yml").read_text())
# 迁移逻辑模拟
store = {"douduo_accounts_v1": "A", "douyixia_home_layout_v1": "new", "douduo_home_layout_v1": "old", "other": 1}
for k in list(store):
    if k.startswith("douduo_"):
        nk = "douyixia_" + k[7:]
        store.setdefault(nk, store[k]); del store[k]
check("迁移模拟不覆盖新值", store == {"douyixia_accounts_v1": "A", "douyixia_home_layout_v1": "new", "other": 1})
print(f"{14-len(fails)}/14")
sys.exit(1 if fails else 0)
