#!/usr/bin/env python3
"""下拉刷新真拉新数据回归：Netflix 海报/网格替换、失败提示。"""
import pathlib
ROOT = pathlib.Path(__file__).resolve().parents[1]
home = (ROOT / 'dou-yixia/DDHomeLayouts.swift').read_text()
feed = (ROOT / 'dou-yixia/DouyinFeedView.swift').read_text()

# prepareRefresh 按 want 真拉，排除当前后不够继续拉官方下一批
prep = feed[feed.index('func prepareRefresh'):feed.index('func replaceRecommendations')]
assert 'want: Int = 6' in prep
assert 'replacement.loadMore(bridge, want: want, pullDownRefresh: true, maxPages: 4)' in prep
assert 'pullDown ? "1"' in feed
assert 'officialItems' in prep  # 官方回同批兜底替换，不误报失败
assert 'rounds < 2' in prep
assert 'previous.contains($0.id)' in prep
assert 'replacement.fill(want - replacement.items.count, relaxed: true)' in prep
# 零增长停，不无限打接口
assert 'count <= before { break }' in prep

# Netflix 刷新先要 18 条换首屏再补齐，失败明说、成功替换并复位
ref = home[home.index('private func refresh() async'):home.index('/// 滚到接近底部时触发')]
assert 'prepareRefresh(bridge, want: 18)' in ref
assert '刷新失败，已保留当前内容' in ref
assert 'feed.replaceRecommendations(with: replacement)' in ref
assert 'heroIndex = 0' in ref and 'selectedPreviewID = nil' in ref
assert '已刷新' in ref
# 朋友/关注刷新关注流、直播刷新直播、推荐刷新热搜海报
assert 'await loadHot(force: true)' in ref
assert 'await m.refresh()' in ref
assert 'liveModel.load(bridge, reset: true)' in ref
# 朋友/直播刷新失败也提示，不静默
assert ref.count('刷新失败，已保留当前内容') >= 3

# 行缓存签名含前 12 条 id，刷新换序必重算
sig = home[home.index('private var rowSignature'):home.index('private var sectionItems')]
assert 'prefix(12)' in sig

# 下拉入口仍在
assert '.refreshable { await Task { await refresh() }.value }' in home
print('pull refresh ok')
