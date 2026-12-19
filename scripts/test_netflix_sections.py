#!/usr/bin/env python3
"""Netflix 大海报下全部/推荐/朋友/直播四页签统一布局回归。"""
import pathlib
ROOT = pathlib.Path(__file__).resolve().parents[1]
home = (ROOT / 'dou-yixia/DDHomeLayouts.swift').read_text()

# 页签顺序与标题
enum = home[home.index('private enum DDNetflixSection'):home.index('final class DDNetflixPreviewPlayer')]
assert 'case all, recommend, friends, live' in enum
for title in ('"全部"', '"推荐"', '"朋友"', '"直播"'):
    assert title in enum, title

# 海报下是页签行，旧「全部 推荐」静态标题已删
ncat = home[home.index('private var ncatHome'):home.index('/// 缩略图按行排')]
assert 'heroCarousel' in ncat and 'netflixSectionTabs' in ncat
assert ncat.index('heroCarousel') < ncat.index('netflixSectionTabs')
assert 'Text("全部")' not in ncat
# 页签空状态在页签下方，海报/页签不被替换
assert 'netflixSectionItems.isEmpty' in ncat
assert 'thumbRows' in ncat

# 四页签同一网格：Netflix 不再朋友/直播换双列
layout = home[home.index('private var layoutContent'):home.index('private var loadMoreSentinel')]
assert 'ncatHome' in layout
assert 'channel == .recommend { ncatHome } else { bilibiliGrid }' not in layout
# Netflix 不再要返回推荐标题栏
assert 'if layout != .douyin, channel != .recommend { channelHeader }' in home

# 数据来源：全部=三者去重合并，朋友=关注流，直播=直播间转卡
items = home[home.index('private var netflixSectionItems'):home.index('private var netflixSectionLoading')]
assert 'allThumbs + follow + live.map(\\.asCardAweme)' in items
assert 'seen.insert(item.id).inserted' in items
assert 'items = live.map(\\.asCardAweme)' in items
# 合并结果缓存，不逐帧整表合并
assert 'rowCache.sectionSignature == sig' in items

# 网格吃页签数据，预览也在页签数据里找
rows = home[home.index('private var thumbRows'):home.index('private func thumbCell')]
assert 'let items = netflixSectionItems' in rows
assert 'netflixSection.rawValue' in rows
assert 'netflixSectionItems.first(where: { $0.id == id })' in home

# 切页签同步频道（加载更多/点开路由），全部补拉朋友+直播
sel = home[home.index('private func selectNetflixSection'):home.index('/// 切到某频道')]
assert 'channel = section.channel' in sel
assert 'ensureLoaded(.follow)' in sel and 'ensureLoaded(.live)' in sel
assert 'selectedPreviewID = nil' in sel

# 切页签不重置滚动（海报不动）
assert '.id(layout == .douyin ? "netflix" : channel.rawValue)' in home
print('netflix sections ok')
