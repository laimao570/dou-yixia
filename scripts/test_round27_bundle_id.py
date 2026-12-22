#!/usr/bin/env python3
"""第二十七轮：bundle ID 改 com.maodouios15.app 全同步；存储键/钥匙串已改名 maodouios15。"""
import json, pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
yml = (root / "project.yml").read_text()
pbx = (root / "maodou.xcodeproj/project.pbxproj").read_text()
info = (root / "maodou/Info.plist").read_text()
pkg = (root / "scripts/package_unsigned.py").read_text()
src1 = json.loads((root / "docs/source/dou-liangxia.json").read_text())
src2 = json.loads((root / "docs/source/dou-liangxia-github.json").read_text())
accounts = (root / "maodou/DYAccounts.swift").read_text()
fails = []
def ck(n, c):
    print(("PASS " if c else "FAIL ") + n)
    if not c: fails.append(n)
ck("project.yml 前缀", "bundleIdPrefix: com.maodouios15" in yml)
ck("project.yml App id", "PRODUCT_BUNDLE_IDENTIFIER: com.maodouios15.app\n" in yml)
ck("project.yml 测试 id", "com.maodouios15.app.uitests" in yml and "com.maodouios15.app.videofit.tests" in yml)
ck("project.yml 无旧 id", "me.rrmm" not in yml)
ck("pbxproj App id 两处", pbx.count("PRODUCT_BUNDLE_IDENTIFIER = com.maodouios15.app;") == 2)
ck("pbxproj 测试 id", pbx.count("com.maodouios15.app.uitests;") == 2 and pbx.count("com.maodouios15.app.videofit.tests;") == 2)
ck("pbxproj 无旧 id", "me.rrmm" not in pbx)
ck("Info.plist 变量引用", "<string>$(PRODUCT_BUNDLE_IDENTIFIER)</string>" in info)
ck("打包脚本写死新 id", "info['CFBundleIdentifier'] = 'com.maodouios15.app'" in pkg and "me.rrmm" not in pkg)
ck("更新源1 bundleIdentifier", src1["apps"][0]["bundleIdentifier"] == "com.maodouios15.app")
ck("更新源2 bundleIdentifier", src2["apps"][0]["bundleIdentifier"] == "com.maodouios15.app")
ck("存储键已改名 maodouios15_*", '"maodouios15_accounts_v1"' in accounts and '"maodouios15_account_current_v1"' in accounts)
ck("钥匙串 service 已改名", '"com.maodouios15.accounts"' in accounts)
print(f"\n{13-len(fails)}/13 passed" if not fails else f"\nFAILED {fails}")
sys.exit(1 if fails else 0)
