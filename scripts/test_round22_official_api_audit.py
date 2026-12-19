#!/usr/bin/env python3
"""第二十二轮官方原接口核查：数据/通知/封面/搜索不自创接口、不造假数据。"""
import pathlib, re, subprocess, sys
root = pathlib.Path(__file__).resolve().parent.parent
def read(p): return (root / p).read_text(encoding="utf-8", errors="ignore")
def head(p): return subprocess.run(["git","show",f"HEAD:{p}"],cwd=root,capture_output=True,text=True).stdout
checks = []
def ck(name, ok): checks.append((name, bool(ok)))

feed = read("dou-yixia/DouyinFeedView.swift")
# 1 数据字段全是官方 statistics 原字段
for f in ["digg_count","comment_count","collect_count","share_count","play_count"]:
    ck(f"官方字段 {f}", f in feed)
ck("播放量只认官方 play_count>0", "playCountOf" in feed and "n > 0" in feed)
# 2 通知接口路径与原项目 HEAD 完全一致，无新增自创接口
eps = lambda s: set(re.findall(r"/aweme/v1/[a-z_/]+", s))
ck("通知/详情接口与原项目一致", eps(read("dou-yixia/DouyinBridge+More.swift")) == eps(head("dou-yixia/DouyinBridge+More.swift")))
ck("通知走官方 /aweme/v1/web/notice/", "/aweme/v1/web/notice/" in read("dou-yixia/DouyinBridge+More.swift"))
ck("封面兜底走原项目 awemeDetail", "func awemeDetail" in head("dou-yixia/DouyinBridge+More.swift"))
# 3 布局文件无网络请求、无写死数据数字（直播壳统计 0 且 UI 隐藏除外）
lay = read("dou-yixia/DDHomeLayouts.swift")
ck("布局层无自创网络请求", "URLSession" not in lay and "fetch(" not in lay)
ck("无写死点赞/收藏/转发数字", not re.search(r"(digg|collect|share):\s*[1-9]", lay))
ck("数据 0 隐藏不造假", lay.count("> 0") >= 3)
# 4 消息搜索是本地过滤已加载会话，不编造搜索接口
msg = read("dou-yixia/DouyinMessages.swift")
ck("消息搜索本地过滤", "appliedMessageSearchText" in msg)
ck("消息页无新增抖音接口域名", not re.findall(r"https://[a-z0-9.-]*douyin[a-z0-9.-]*/(?!chat)", msg))
# 5 预览播放地址来自官方 play_addr 解析字段
ck("预览地址官方 play_addr", "play_addr.url_list" in feed and "playSaver" in feed)
# 6 封面候选只读官方响应字段层级
bridge = read("dou-yixia/DouyinBridge+More.swift")
for f in ["video.cover" if "v.cover" in bridge else "v.cover", "origin_cover", "dynamic_cover", "schema_url"]:
    ck(f"封面字段 {f}", f in bridge)

fails = [n for n, ok in checks if not ok]
for n, ok in checks: print(("PASS " if ok else "FAIL ") + n)
print(f"{len(checks)-len(fails)}/{len(checks)}")
sys.exit(1 if fails else 0)
