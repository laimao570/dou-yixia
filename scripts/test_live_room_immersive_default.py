#!/usr/bin/env python3
"""直播间默认沉浸（洋洋 2026-12-22）：进房铺满、人数旁无沉浸按钮、
下方聊天框/礼物/转发/更多统一美观。"""
import pathlib, sys
r = pathlib.Path(__file__).resolve().parent.parent
h = (r / "dou-yixia/DouyinLiveRoom.swift").read_text()
feed = (r / "dou-yixia/DouyinFeedView.swift").read_text()
header = h[h.index("private func headerRow"):h.index("private var ownerBlock")]
checks = [
    ("进房默认沉浸铺满", "let fillWidth = model.entered ? true : model.fillScreen" in h),
    ("不改全局偏好", "不改全局铺满偏好" in h),
    ("人数旁无沉浸按钮", "fillButton" not in header and "live.room.close" in header),
    ("房内只剩预览铺满钮", h.count("fillButton") == 2),  # 定义 + 预览态一处
    ("底部按钮统一40玻璃44热区", h.count(".frame(width: 40, height: 40).ddMediaGlassCircle()") == 3),
    ("聊天框表情圆钮", "Circle().fill(Color.white.opacity(0.12))" in h),
    ("发送红胶囊", "Capsule().fill(theme.status.danger.color(for: scheme))" in h
     and "live.chat.send" in h),
    ("退出直回主界面", "onExitRoom?()" in h and feed.count("onExitRoom: onBackHome") == 2),
    ("聊天输入隔离", "private struct DYLiveCommentInput: View" in h
     and "let roomInput: AnyView = isCurrent ? AnyView(commentInput) : AnyView(EmptyView())" in h and "input: roomInput" in h),
    ("键盘不叠动画", "点聊天框异常卡顿" in h and "abs(keyboardOverlap - overlap) > 2" in h),
    ("功能不变", all(x in h for x in ["live.room.gift", "live.room.share",
     "live.room.more", "live.chat.input", "live.chat.emoji"])),
]
bad = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(("PASS " if ok else "FAIL ") + n)
sys.exit(1 if bad else 0)
