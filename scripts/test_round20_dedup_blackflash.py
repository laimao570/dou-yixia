#!/usr/bin/env python3
"""第二十轮：主页全局去重 + 退出重进黑闪 + 通知页只留 dou一下 更新。"""
import pathlib
root = pathlib.Path(__file__).resolve().parent.parent
home = (root / "DouDuo/DDHomeLayouts.swift").read_text()
app = (root / "DouDuo/DouDuoApp.swift").read_text()
appearance = (root / "DouDuo/DDAppearance.swift").read_text()
notices = (root / "DouDuo/ODNotices.swift").read_text()
settings = (root / "DouDuo/DYSettingsScreen.swift").read_text()
project = (root / "project.yml").read_text()
plist = (root / "DouDuo/Info.plist").read_text()

# --- 去重逻辑模拟（与 Swift claim/claimCategories 同口径） ---
def simulate(feed, daily_candidates, candidates):
    claimed, rows = set(), {}
    def claim(cands, limit, into=None):
        out = list(into or [])
        for i in cands:
            if len(out) >= limit:
                break
            if i not in claimed:
                claimed.add(i); out.append(i)
        return out
    daily = claim(daily_candidates, 5)
    rows["all"] = claim(feed, 6)
    def claim_categories(limit):
        progressed = True
        while progressed:
            progressed = False
            for cat, cands in candidates.items():
                cur = rows.get(cat, [])
                if len(cur) >= limit:
                    continue
                nxt = claim(cands, len(cur) + 1, cur)
                if len(nxt) > len(cur):
                    rows[cat] = nxt; progressed = True
    claim_categories(8)
    rows["all"] = claim(feed, 12, rows["all"])
    claim_categories(18)
    return daily, rows

feed = [f"v{i}" for i in range(36)]
candidates = {
    "funny": ["v0", "v1", "v7", "v8", "s1", "s2"],          # v0/v1 与全部重叠，s* 搜索补充
    "food": ["v1", "v9", "v10", "s1", "s3"],                # v1 跨分类、s1 跨搜索重复
    "game": ["v2", "v11"],
}
daily, rows = simulate(feed, feed[3:], candidates)
everything = daily + [i for r in rows.values() for i in r]
checks = [
    ("模拟:全页无重复", len(everything) == len(set(everything))),
    ("模拟:全部保底不空", len(rows["all"]) >= 6),
    ("模拟:搜索补充不重复", everything.count("s1") == 1),
    ("模拟:每日推荐不与行重复", not set(daily) & {i for r in rows.values() for i in r}),
    # --- Swift 静态断言 ---
    ("全局claimed认领", "var claimed = Set<String>()" in home and "claimed.insert(item.id).inserted" in home),
    ("占位轮转填充删除", "rotated.filter" not in home and "offset = idx * 3" not in home),
    ("全部保底6补12", "claim(uniqueFeed, limit: 6)" in home and "claim(uniqueFeed, limit: 12" in home),
    ("分类轮流认领8/18", "claimCategories(limit: 8)" in home and "claimCategories(limit: 18)" in home),
    ("空分类行不显示", "if rowItems(cat).isEmpty" in home),
    ("抖音首批36", "layout == .douyin ? 36 : 18" in home),
    ("启动屏底色project", "INFOPLIST_KEY_UILaunchScreen_BackgroundColor: AppBackground" in project
     and "UIColorName: AppBackground" in project),
    ("启动屏底色plist", "<key>UILaunchScreen</key>" in plist and "<string>AppBackground</string>" in plist),
    ("窗口底色统一", "window.backgroundColor = DDPalette.uiBackground" in appearance),
    ("根底色先行", "DDPalette.background.ignoresSafeArea()" in app),
    ("回前台遮罩", "DDResumeCover.show()" in app and "DDResumeCover.hide()" in app
     and "enum DDResumeCover" in app),
    ("远程通知源断开", "notices.json" not in notices and "URLSession" not in notices),
    ("通知只留内置更新", "_ = remote" in notices and "DDUpdateNotices.all.sorted" in notices),
    ("旧通知缓存清理", "removeObject(forKey: Self.cacheKey)" in notices),
    ("设置副标题更新内容", "dou一下 更新内容" in settings),
]
failed = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(("PASS " if ok else "FAIL ") + n)
raise SystemExit(1 if failed else 0)
