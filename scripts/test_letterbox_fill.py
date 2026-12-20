#!/usr/bin/env python3
"""黑边：默认纯黑上下一致（换键重置旧存档），设置手动打开才封面模糊铺底；实时环境光已删。"""
import pathlib, sys
ROOT = pathlib.Path(__file__).resolve().parent.parent
R = ROOT / "dou-yixia"
f = (R / "DYLetterboxFill.swift").read_text()
sv = (R / "ShortVideoPlayer.swift").read_text()
lp = (R / "DYFeedLivePage.swift").read_text()
lr = (R / "DouyinLiveRoom.swift").read_text()
fv = (R / "DYPreloader.swift").read_text()  # 预热池已从 DouyinFeedView 拆出
fails = []
def check(ok, msg):
    print(("PASS " if ok else "FAIL ") + msg)
    if not ok: fails.append(msg)

check("static let defaultOn = false" in f and "douyin_letterbox_blur_v2" in f, "默认纯黑，换键重置旧默认开存档")
check("ImageCache.shared.loadThumb(url, maxPixel: 96)" in f and "NSCache<NSURL, DYCoverArt>" in f, "封面只取小图、处理一次并缓存")
check("CADisplayLink" not in f and "Timer(" not in f and "copyPixelBuffer" not in f, "不跑定时器、不取帧")
for gone in ("DYVideoAmbient.swift", "DYLiveAmbient.swift", "DYDeskLight.swift"):
    check(not (R / gone).exists(), f"逐帧环境光已删：{gone}")
allsrc = "".join(p.read_text() for p in R.glob("*.swift"))
for gone in ("DYAmbientBackdrop(", "DYLiveAmbientBackdrop(", "DYVideoAmbient.", ".dyDeskLight("):
    check(gone not in allsrc, f"没有残留引用：{gone}")
check("if letterboxBlur, !fillsVideoPlane" in sv and "DYCoverBackdrop(url: posterURL)" in sv, "短视频：开关开着就画，不等当前条")
check("DYCoverBackdrop(url: live.cover" in lp and "if letterboxBlur {" in lp, "推荐直播：封面模糊，不截画面")
check("letterboxBlur ? .clear : .black" in lr, "直播间：开填充时画面留边透明")
check("_ = await DYCoverArt.load(c)" in fv and "let art = DYLetterboxFill.on" in fv, "预热池提前算好封面模糊图")
check("if let hit = DYCoverArt.cached(url)" in f and ".animation(" not in f, "已缓存的同步显示、不淡入")
check("Color.black.opacity(dim)" in f and "LinearGradient" not in f, "手动开填充时上下同色：整屏均匀压暗，无断层")
sys.exit(1 if fails else 0)
