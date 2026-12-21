#!/usr/bin/env python3
"""直播封面对齐 DouDuo/官方口径：20s保鲜90s过期、离屏取消、拒黑帧、进房不用海报。"""
import pathlib,sys
r=pathlib.Path(__file__).resolve().parent.parent
h=(r/"dou-yixia/DDHomeLayouts.swift").read_text()
q=(r/"dou-yixia/DYSearchPresentation.swift").read_text()
u=(r/"dou-yixia/DouyinLiveRoom.swift").read_text()
checks=[
 ("20保鲜90过期","freshSeconds: TimeInterval = 20" in h and "showSeconds: TimeInterval = 90" in h),
 ("旧帧垫显后台重抓","isFresh(roomID: live.roomID)" in h),
 ("离屏真取消","withTaskCancellationHandler" in h and "task.cancel()" in h),
 ("队列取消不占名额","cancelWaiter" in h and "release(); return false" in h),
 ("取消不记失败","else if !Task.isCancelled" in h),
 ("拒近黑帧","Self.isNearBlack(image)" in h),
 ("单路5秒","for _ in 0..<50" in h),
 ("失败10秒重试","< 10" in h),
 ("搜索同口径","DDLiveFrameCover.freshSeconds" in q),
 ("进房帧优先","DDLiveFrameCover.shared.cached(roomID: room.id)" in u),
 ("进房不用海报顶替","绝不拿 room.cover" in u),
 ("网格仍不用海报","? [] // 直播不用静态海报" in h),
]
bad=[n for n,ok in checks if not ok]
for n,ok in checks: print(("PASS " if ok else "FAIL ")+n)
sys.exit(1 if bad else 0)
