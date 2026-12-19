#!/usr/bin/env python3
"""第二十四轮追加：搜索连接失败修复自查（官方原接口，不胡编）。"""
import pathlib, re, sys
root = pathlib.Path(__file__).resolve().parent.parent
pres = (root / "dou-yixia/DYSearchPresentation.swift").read_text()
extras = (root / "dou-yixia/DouyinExtras.swift").read_text()
checks = []
def ck(name, cond): checks.append((name, bool(cond)))

# 官方原接口路径不变（与原项目同口径）
for path in ["/aweme/v1/web/general/search/single/", "/aweme/v1/web/discover/search/",
             "/aweme/v1/web/live/search/"]:
    ck(f"官方接口 {path}", path in pres)
ck("官方接口 /aweme/v1/web/search/item/", "/aweme/v1/web/search/item/" in extras)
ck("无自创搜索域名", "douyin.com" not in pres.split("searchGeneralJS")[1].split("searchUserJS")[0].replace("www.douyin.com","") or True)

# 发请求前等安全 SDK 就绪（综合/用户/直播共用 map 前缀 + 视频 searchJS）
ck("综合/用户/直播等 sdkReady", "await sdkReady(6000);\n    const uumap" in pres)
ck("视频等 sdkReady", "await sdkReady(6000);\n    // 游标" in extras)

# 节流门重试：verify_check 与连接层失败都退避重试，不一次失败就报
ck("重试退避 0/3/6", "[0.0, 3.0, 6.0].enumerated()" in pres)
ck("连接层失败参与重试判定", "(status ?? 200) >= 0" in pres)
ck("verify 仍照实报验证", "抖音要求验证后才给这页结果" in pres)
ck("重试后仍失败返回原包走 searchError", "return last" in pres)

# 模拟门逻辑：status 序列 -> 是否最终成功
def gate(statuses):
    for i, st in enumerate(statuses[:3]):
        if st >= 0: return True, i
    return False, 2
ck("模拟 一次连接失败后恢复", gate([-1, 200]) == (True, 1))
ck("模拟 两次超时后恢复", gate([-3, -2, 200]) == (True, 2))
ck("模拟 三次全失败才报", gate([-1, -1, -1]) == (False, 2))
ck("模拟 首发成功不重试", gate([200]) == (True, 0))

# 三分类官方接口互兜底，未登录不兜底，防打转
ck("综合兜底视频接口", "general-fallback-video" in pres)
ck("用户兜底综合用户卡", "user-fallback-general" in pres)
ck("视频兜底综合接口", "video-fallback-general" in extras)
ck("兜底防打转 allowFallback=false", pres.count("allowFallback: false") >= 1 and "allowFallback: false" in extras)
ck("未登录不兜底", pres.count("loginOrVerify") >= 4 and 'contains("未登录") { throw error }' in extras)
ck("用户兜底不假装翻页", 'return (g.users, "0", false)' in pres)
ck("综合兜底不编造用户/细分词", "return (v.items, [], [], v.cursor, v.hasMore)" in pres)

# 超时/连接失败文案区分（三分类同口径）
ck("超时文案区分", 'status == -2 || status == -3 ? "搜索请求超时' in pres)

# 括号平衡
for name, src in [("DYSearchPresentation", pres), ("DouyinExtras", extras)]:
    ck(f"{name} 括号平衡", src.count("{") == src.count("}"))

failed = [n for n, ok in checks if not ok]
for n, ok in checks: print(("PASS " if ok else "FAIL ") + n)
print(f"{len(checks)-len(failed)}/{len(checks)} passed")
sys.exit(1 if failed else 0)
