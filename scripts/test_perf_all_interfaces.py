#!/usr/bin/env python3
"""全界面流畅度优化断言：静态玻璃零采样、小图降采样、量宽不重复写状态。"""
import pathlib, re, sys
ROOT = pathlib.Path(__file__).resolve().parents[1]
SRC = ROOT / "dou-yixia"
def read(n): return (SRC / n).read_text()
checks = []
def ck(name, ok): checks.append((name, bool(ok)))

theme = read("Theme.swift")
ck("静态玻璃零采样", "sampling: false" in theme and "ddSystemGlassStatic" in theme)
ck("静态面补雾面保观感", "effective == .frosted || !on" in theme)
ck("玻璃阴影半径收小", "radius: 8, y: 3" in theme)
ck("底部胶囊仍真玻璃", "func ddLiquidGlassCapsule" in theme and "ddLiquidGlass(in: .capsule" in theme)
ck("扇形展开仍采样", "sampling: expanded" in theme)

cache = read("CachedAsyncImage.swift")
ck("图片任务含缩略尺寸", "thumbnailMaxPixel ?? 0" in cache)
ck("失败状态同值不写", "if failed { failed = false }" in cache)
ck("同图不写状态", "if uiImage !== img" in cache)

home = read("DDHomeLayouts.swift")
ck("标题量宽同值不写", "abs(textWidth - $0.width) > 0.5" in home)
ck("容器宽同值不写", "abs(containerWidth - w) > 0.5" in home)
ck("封面构建时命中", "_uiImage = State(initialValue: item.coverURLs.lazy" in home)
ck("封面 body 不扫候选", "uiImage ?? memoryHit" not in home)

ck("标题默认静止", "var active: Bool = false" in home)
ck("Netflix原标题不滚动", "active: false" in home and "active: selected" not in home)
ck("Netflix预览标题滚动", "font: .headline, color: fg, rewind: true, active: true" in home)
ck("Bilibili点选标题滚动", home.count("titleActive: selectedCardID == item.id") == 2)
ck("YouTube/Bilibili标题认点选", home.count("active: titleActive") == 2)
ck("点标题预览封面直达", home.count("titleAction: { toggleCardPreview(item) }") == 2 and home.count("action: { open(item) }") == 2)

search = read("DYSearchPresentation.swift")
ck("搜索细分词惰性横滑", "LazyHStack(spacing: 8)" in search)

# 小框图片不得走原图：只允许图集/评论大图两处无缩略尺寸
allowed = {"DYGalleryMusic.swift", "DouyinFeedView.swift"}
bad = []
for f in SRC.glob("*.swift"):
    for i, line in enumerate(f.read_text().splitlines(), 1):
        if "CachedAsyncImage(url:" in line and "thumbnailMaxPixel" not in line and f.name not in allowed:
            bad.append(f"{f.name}:{i}")
ck(f"小图全降采样（残留 {bad}）", not bad)

player = read("ShortVideoPlayer.swift")
ck("音轨自己记账", "return !outMuted" in player and "tracks.contains" not in player)
ck("primeObs随detach摘除", player.count("primeObs?.invalidate()") >= 2)
ck("交接旧播放器立刻停", "old.pause()" in player)
ck("滑走降缓冲", "preferredForwardBufferDuration = active" in player)
ck("预热领走恢复缓冲", "预热领走恢复播放档缓冲" in player)
keeper = read("DDHighRefreshKeeper.swift")
ck("偏热停满帧", "guard thermal == .nominal else" in keeper)
ck("省电帧率即时生效", "DDHighRefreshKeeper.shared.sync()" in read("DYSettingsScreen.swift"))
ck("弹幕诊断只DEBUG", "#if DEBUG" in read("DYDanmakuEngine.swift"))
ck("归还池降缓冲", "item.preferredForwardBufferDuration = 6" in read("DYPreloader.swift"))

failed = [n for n, ok in checks if not ok]
for n, ok in checks: print(("PASS " if ok else "FAIL ") + n)
print(f"{len(checks)-len(failed)}/{len(checks)}")
sys.exit(1 if failed else 0)
