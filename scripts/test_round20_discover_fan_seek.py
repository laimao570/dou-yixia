#!/usr/bin/env python3
"""第二十轮追加：发现改名朋友/直播、朋友/直播真界面、扇形固定右下口径、进度条可拖+预览跟手。"""
import pathlib
root = pathlib.Path(__file__).resolve().parent.parent
home = (root / "dou-yixia/DDHomeLayouts.swift").read_text()
feed = (root / "dou-yixia/DouyinFeedView.swift").read_text()
msgs = (root / "dou-yixia/DouyinMessages.swift").read_text()
dock = (root / "dou-yixia/DYNavigationDock.swift").read_text()
player = (root / "dou-yixia/ShortVideoPlayer.swift").read_text()
readme = (root / "README.md").read_text()

checks = [
    # 1 改名：发现行/频道菜单/README 频道表述无旧名（直播流=推流义保留）
    ("发现行改名", 'row("朋友"' in home and 'row("直播"' in home
     and 'row("朋友流"' not in home and 'row("直播流"' not in home),
    ("频道菜单改名", 'Button("朋友")' in feed and 'Button("直播")' in feed
     and 'Button("朋友流")' not in feed and 'Button("直播流")' not in feed),
    ("README频道改名", "朋友流" not in readme and "朋友 / 直播并入发现" in readme),
    # 2 朋友/直播真界面：ncat 主页只属推荐，朋友/直播走频道列表 + 标题栏返回
    ("ncat只属推荐", "if channel == .recommend { ncatHome } else { bilibiliGrid }" in home),
    ("发现详情标题栏", "discoverDetailHeader" in home
     and 'channel == .live ? "直播" : "朋友"' in home
     and "discoverDetail = nil" in home),
    ("频道数据按频道取", "case .follow: followHolder.model(bridge).items" in home
     and "case .live: liveModel.rooms.map(\\.asCardAweme)" in home),
    # 3 扇形固定右下口径朝左上，不按拖动位置镜像（视频+消息统一）
    ("视频扇形固定左上", "expandsLeft: true, expandsUp: true" in feed
     and "railExpandsLeft" not in feed and "railExpandsUp" not in feed),
    ("消息扇形固定左上", "private var fanExpandsLeft: Bool { true }" in msgs
     and "private var fanExpandsUp: Bool { true }" in msgs),
    # 视频页完整性（上一轮扇形编辑误删声明/body 已从远程恢复）
    ("视频页body与声明恢复", "struct DYUpstreamVideoPage: View" in feed
     and feed.count("var body: some View") >= 10
     and "@State private var railExpanded = false" in feed
     and "private func info(_ fg: Color)" in feed),
    # 4 进度条可拖：边缘手势同时识别不吃横拖、进度条高优先级+加大热区
    ("边缘手势不吃横拖", ".simultaneousGesture(\n            DragGesture(minimumDistance: 6)" in dock),
    ("进度条高优先级", ".highPriorityGesture(DragGesture(minimumDistance: 0)" in player),
    ("进度条热区加大", ".padding(.top, 24 * ui)" in player and ".padding(.bottom, 14 * ui)" in player),
    # 预览跟随手指：落点 x 记录、气泡按 x 定位钳屏内、松手清
    ("预览跟随手指", "seekFingerX = v.location.x" in player
     and "min(max(fx, 124 * ui)" in player
     and "seekFingerX = nil" in player),
    ("预览时间与缩略图", "Text(fmt(seekPreview))" in player and "previewImage" in player
     and "requestPreview(seekPreview)" in player),
    ("松手跳转", ".onEnded { _ in if seeking { finishSeek() } }" in player
     and "seekTo(target)" in player),
]
failed = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(("PASS " if ok else "FAIL ") + n)
raise SystemExit(1 if failed else 0)
