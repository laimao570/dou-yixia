#!/usr/bin/env python3
"""第十九轮追加：上滑切视频/退出应用流畅度静态断言。"""
import pathlib
root = pathlib.Path(__file__).resolve().parent.parent
ranker = (root / "dou-yixia/DDRecommendRanker.swift").read_text()
host = (root / "dou-yixia/DYRecommendFeedHost.swift").read_text()
feed = (root / "dou-yixia/DouyinFeedView.swift").read_text()
pre = (root / "dou-yixia/DYPreloader.swift").read_text()
player = (root / "dou-yixia/ShortVideoPlayer.swift").read_text()
cache = (root / "dou-yixia/DYCacheLimit.swift").read_text()
checks = [
    ("画像衰减限频1小时", "now - updatedAt > 3600" in ranker),
    ("画像剪枝只超上限", "authorWeights.count > 360" in ranker and "topicWeights.count > 360" in ranker),
    ("画像落盘合并后台", "scheduleSave()" in ranker and "asyncAfter(deadline: .now() + 3)" in ranker),
    ("画像不在bump同步编码", "let profile = Profile(authors: authorWeights" not in ranker),
    ("进度盒子定义", "final class DYResumeBox" in host),
    ("两套界面进度盒子", feed.count("DYResumeBox(handoff?.positions") == 2 and feed.count("var resume: [String: Double]") == 2),
    ("进度不再是State字典", "@State var resume: [String: Double]" not in feed),
    ("缓存聚焦延后落定", ".milliseconds(450)" in host and "DDNowPlaying.id == curID" in host),
    ("预热释放延后", "let leaving = players.filter" in pre and ".milliseconds(400)" in pre),
    ("退出关会话后台", "一律挪到后台队列" in player and "reason == .cover" not in player.split("deactivateSessionOffMain()")[0][-800:]),
    ("退出清理延后", ".seconds(1.2)" in cache),
    ("网页缓存清理限频", "douliangxia_webcache_trim_at_v1" in cache),
]
failed = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(("PASS " if ok else "FAIL ") + n)
raise SystemExit(1 if failed else 0)
