#!/usr/bin/env python3
"""朋友页回归：有数据连续翻页刷得出；真没有只显示没有新作品、无重试按钮，下拉刷新重试。"""
import pathlib
ROOT = pathlib.Path(__file__).resolve().parents[1]
home = (ROOT / 'dou-yixia/DDHomeLayouts.swift').read_text()
feed = (ROOT / 'dou-yixia/DouyinFeedView.swift').read_text()
extras = (ROOT / 'dou-yixia/DouyinExtras.swift').read_text()
checks = []
def ck(name, cond): checks.append((name, bool(cond)))

# 关系字段：顶层与 follow_info 嵌套都认，关注流包装层字段不丢
ck('follow_info嵌套', 'fi.follow_status' in feed and 'fi.follower_status' in feed)
ck('special字段', 'special_follow_status' in feed and 'fi.special_follow_status' in feed)
ck('包装层合并', "for (const k of ['follow_status', 'follower_status', 'special_follow_status'])" in extras)

# 朋友只放关系作品、不编造
friend = home[home.index('static func friendSorted'):home.index('/// 互相关注判定')]
ck('朋友只放关系', 'let pool = items.filter { relationBoost($0) > 0 }' in friend)

# 不能只看第一页：切页签/下拉后连续翻页补拉
prime = home[home.index('private func primeFriends'):home.index('/// 滚到接近底部时触发')]
ck('补拉到一屏', 'friendSorted(m.items).count < 12' in prime)
ck('补拉有上限', 'pages < 8' in prime and 'm.hasMore' in prime)
ck('补拉加载态', 'friendsPriming = true' in prime)
ck('切页签补拉', home.count('await primeFriends()') >= 2)
ck('加载中排队', 'while m.loading' in home)
loadmore = home[home.index('private func loadMoreCurrent'):home.index('/// 卡片滑到倒数第 4 张')]
ck('滚底继续翻找', 'extraPages < 6' in loadmore)
ck('未刷到不判停', 'followHolder.model(bridge).items.count > followBefore' in loadmore)

# 真没有：显示没有新作品、无重试按钮（两处空状态 + 底部哨兵）
ck('空文案', 'case .friends: "朋友还没有新作品"' in home)
ck('空状态无重试', home.count('if homeSection != .friends') >= 2)
ck('哨兵无重试', 'stalledChannels.contains(channel), homeSection != .friends' in home)
# 下拉刷新入口：Netflix 与 Bilibili/YouTube 空状态都能下拉
ck('下拉刷新', home.count('.refreshable { await refresh() }') >= 2)
ck('朋友加载态', 'case .friends: followHolder.model(bridge).loading || friendsPriming' in home)

failed = [n for n, ok in checks if not ok]
for n, ok in checks: print(('PASS ' if ok else 'FAIL ') + n)
assert not failed, failed
print(f'friends empty {len(checks)}/{len(checks)} ok')
