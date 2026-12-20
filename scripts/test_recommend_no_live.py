#!/usr/bin/env python3
"""推荐内容不含直播：中央过滤、网格、海报、设置与直播页签保留。"""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
feed = (ROOT / "dou-yixia/DouyinFeedView.swift").read_text()
home = (ROOT / "dou-yixia/DDHomeLayouts.swift").read_text()
settings = (ROOT / "dou-yixia/DYSettingsScreen.swift").read_text()
extras = (ROOT / "dou-yixia/DYFeedLivePage.swift").read_text()

checks = [
    ("中央过滤无条件剔除直播", "return items.filter { $0.live == nil && (ads || $0.isAd != true) }" in feed),
    ("旧直播开关不再放行", 'defaults.object(forKey: "douyin_feed_live_v1")' not in feed),
    ("沉浸推荐不再监听直播开关", "feedLiveOn" not in feed),
    ("刷新替换再过滤", "items = allowedRecommendations(replacement.items)" in feed),
    ("推荐网格挡旧缓存直播", "items = feed.items.filter { $0.live == nil && seen.insert($0.id).inserted }" in home),
    ("热搜海报只取非直播", "$0.live == nil && DDNetflixPreviewPlayer.url(for: $0) != nil" in home),
    ("热搜缓存直播失效", "if let cached = hotItems[hot.word], cached.live == nil" in home),
    ("海报渲染挡直播", "hotItems[hot.word].flatMap { $0.live == nil ? $0 : nil }" in home),
    ("设置删除插入直播开关", "settings.feed.live" not in settings and "推荐里插入直播间" not in settings),
    ("推荐直播预热关闭", "static var liveEnabled: Bool { false }" in extras),
    ("直播页签仍显示直播", "items = live.map(\\.asCardAweme)" in home),
    ("直播卡点开仍进直播", 'onImmersive("live", nil)' in home),
]
for name, ok in checks:
    print(("PASS " if ok else "FAIL ") + name)
raise SystemExit(0 if all(ok for _, ok in checks) else 1)
