#!/usr/bin/env python3
"""首页大改回归：热搜静态海报 + 推荐/关注/朋友/直播页签 + 布局进底栏。"""
import pathlib
ROOT = pathlib.Path(__file__).resolve().parents[1]
home = (ROOT / 'dou-yixia/DDHomeLayouts.swift').read_text()
dock = (ROOT / 'dou-yixia/DYNavigationDock.swift').read_text()
feed = (ROOT / 'dou-yixia/DouyinFeedView.swift').read_text()
checks = []
def ck(name, cond):
    checks.append((name, bool(cond)))

# 页签顺序：推荐/关注/朋友/直播，去掉全部
enum = home[home.index('private enum DDHomeSection'):home.index('final class DDNetflixPreviewPlayer')]
ck('页签顺序', 'case recommend, follow, friends, live' in enum)
ck('无全部页签', 'case all' not in enum and '"全部"' not in enum)
for t in ('"推荐"', '"关注"', '"朋友"', '"直播"'):
    ck(f'页签{t}', t in enum)

# 页签行左对齐 + 右搜索框假输入框 + 三布局同高
tabs = home[home.index('private var homeSectionTabs'):home.index('@ViewBuilder\n    private var ncatHome')]
ck('搜索框', 'douyin.home.searchBox' in tabs and 'DYSearchSession()' in tabs)
ck('页签同高44', '.frame(height: 44)' in tabs)
ck('Bili/YT顶部同页签', 'if layout != .douyin && mainTab == .home { topBar }' in home)
ck('下方卡片样式保留', 'youtubeList' in home and 'bilibiliGrid' in home)
# 三布局同一页签行：Netflix 海报下 ncatHome 与 Bilibili/YouTube 顶部 topBar 共用 homeSectionTabs，按 allCases 顺序渲染
ck('页签按allCases渲染', 'ForEach(DDHomeSection.allCases' in tabs)
ck('三布局共用页签行', home.count('homeSectionTabs') == 3 and 'homeSectionTabs' in home[home.index('private var topBar'):home.index('@ViewBuilder\n    private var content')] and 'homeSectionTabs' in home[home.index('private var ncatHome'):home.index('/// 缩略图按行排')])

# 热搜海报：官方词全量、逐词官方搜索首条、排名词、静态封面不播、左右滑
hero = home[home.index('private func loadHot'):home.index('// MARK: 底栏')]
ck('官方热搜', 'bridge.hotSearch()' in hero)
ck('逐词搜索首条', 'bridge.search(hot.word' in hero and 'r.items.first' in hero)
ck('只放对应海报', 'ForEach(Array(posters.enumerated())' in hero and 'let posters = hotPosters' in hero)
ck('排名+热搜词', '热搜 \\(poster.rank + 1)' in hero and 'Text(hot.word)' in hero)
ck('静态海报无播放层', 'DDNetflixPreviewLayer' not in hero and 'hot.cover.flatMap(URL.init(string:))' in hero)
ck('无海报播放器', 'hotPlayer' not in home)
ck('左右滑分页', '.scrollTargetBehavior(.paging)' in hero)
ck('自动轮播', 'heroScrollID = heroIndex + 1' in hero and '.easeInOut(duration: 0.45)' in hero)
ck('无每日推荐海报', '每日推荐' not in hero)

# 数据口径：官方优先，朋友时间+关系，关注剔除互关
items = home[home.index('private var sectionItems'):home.index('private var sectionLoading')]
ck('推荐官方流', 'items = feed.items.filter' in items)
ck('直播官方原序', 'items = live.map(\\.asCardAweme)' in items)
ck('关注内容对应', 'case .follow:' in items and '!Self.isMutual($0)' in items)
ck('朋友内容对应', 'case .friends:' in items and 'Self.friendSorted(' in items)
friend = home[home.index('static func friendSorted'):home.index('/// 互相关注判定')]
ck('朋友只放关系', 'let pool = items.filter { relationBoost($0) > 0 }' in friend)
ck('朋友不编造', 'qualified.isEmpty ? items' not in friend)
ck('密友>互关>粉丝', '12 * 3600' in friend and '6 * 3600' in friend and '3 * 3600' in friend)
ck('时间优先', 'publishedAt ?? 0) + relationBoost' in friend)

# 布局按钮进底栏胶囊我的后面四项，左上角不再有
ck('主页底栏布局', home.count('DDLayoutModeButton(dock: true)') == 1)
ck('经典底栏布局', dock.count('DDLayoutModeButton(dock: true)') == 1)
ck('胶囊四项宽288', home.count('frame(maxWidth: 288)') >= 1 and 'frame(maxWidth: 288)' in dock)
ck('左上角无布局按钮', 'DDLayoutModeButton(onBack' not in feed)
ck('沉浸返回保留', feed.count('返回首页') >= 2)

# 无半成品残留
for bad in ('dailyPicks', 'netflixAllPrimed', 'homeSection = .all'):
    ck(f'无残留{bad}', bad not in home)

failed = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(('PASS ' if ok else 'FAIL ') + n)
assert not failed, failed
print(f'home redesign {len(checks)}/{len(checks)} ok')
