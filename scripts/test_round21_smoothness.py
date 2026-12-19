#!/usr/bin/env python3
"""第二十一轮流畅优化静态断言：首屏第一条起播 / 转发不预加载 / 黑边透明 / 网页就绪重置。"""
from pathlib import Path

root = Path(__file__).resolve().parents[1]
feed = (root / "dou-yixia/DouyinFeedView.swift").read_text()
msgs = (root / "dou-yixia/DouyinMessages.swift").read_text()
player = (root / "dou-yixia/ShortVideoPlayer.swift").read_text()

checks = []
def check(name, ok):
    checks.append((name, bool(ok)))

# 1 首屏第一条起播
check("loadMore 有 onFirstPlayable 回调", "onFirstPlayable: (() -> Void)? = nil" in feed)
check("空到有第一条才回调一次", "var announcedFirst = !items.isEmpty" in feed and "announcedFirst = true" in feed)
check("每页 fill 后都尝试宣布首条", feed.count("announceFirstIfNeeded()") >= 3)
check("两套界面冷启动都接首条起播", feed.count("feed.loadMore(bridge, onFirstPlayable:") == 2)
check("首条回调设当前条并 focus", feed.count("scrollID = currentID\n                            focusCurrent()") == 2)

# 2 转发不预加载
check("推荐页不再预加载分享网页", "cachedNative.preload" not in feed and "cancelPreload" not in feed)
check("转发模型删除 preload/cancelPreload", "func preload" not in msgs and "func cancelPreload" not in msgs)
check("发送时现建网页保留", "DDFORWARD send web-create" in msgs and "makeWeb(model: self)" in msgs)
check("闲置 45 秒释放网页", "scheduleWebRelease" in msgs and ".seconds(45)" in msgs and "func releaseWeb()" in msgs)
check("面板关闭触发释放计时", "else { scheduleWebRelease() }" in msgs)
check("发送中不释放（顺延）", "if self.sending { self.scheduleWebRelease(); return }" in msgs)

# 3 黑边模糊填充不被盖
check("画面层留边透明", "backgroundColor = .clear" in player and "playerLayer.backgroundColor = UIColor.clear.cgColor" in player)
check("关填充仍有黑底兜底", "Color.black" in player)
check("VLC 留边随填充开关", "letterbox: letterboxBlur ? .clear : .black" in player)
check("封面模糊铺底保留", "DYCoverBackdrop(url: posterURL)" in player)

# 4 网页就绪重置
check("didCommit 重置就绪", "func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!)" in feed
      and "ready = false\n        markSignPending()" in feed)
check("didFinish 延迟回调比对代次", "let gen = signGen" in feed and "guard let self, self.signGen == gen else { return }" in feed)
check("挂钩等待后比对代次", feed.count("guard gen == self.signGen else { return }") >= 3)
check("finishSigning 要求 ready", 'guard startURL.host == "www.douyin.com", ready, gen == signGen' in feed)

failed = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(("PASS " if ok else "FAIL ") + n)
print(f"{len(checks) - len(failed)}/{len(checks)} passed")
raise SystemExit(1 if failed else 0)
