#!/usr/bin/env python3
"""Netflix 顶部海报换壁纸（洋洋 2026-12-22）：每日随机 40 张横屏、
6 秒一张循环、热搜与全部叠加文字去掉，其他不动。"""
import pathlib
ROOT = pathlib.Path(__file__).resolve().parents[1]
home = (ROOT / 'dou-yixia/DDHomeLayouts.swift').read_text()
wall = (ROOT / 'dou-yixia/DDWallpaperPoster.swift').read_text()
hero = home[home.index('private func loadWallpapers'):home.index('// MARK: 底栏')]
checks = []
def ck(name, cond): checks.append((name, bool(cond)))
ck('热搜海报去掉', 'hotPosters' not in home and 'loadHot' not in home and 'ensureHotItem' not in home)
ck('搜索页热搜不动', 'hotSearch()' in (ROOT / 'dou-yixia/DouyinExtras.swift').read_text())
ck('海报无文字', 'Text(' not in hero)
ck('每日40张', 'pool.prefix(40)' in wall)
ck('日期种子当天固定', 'dayKey' in wall and 'SeededRNG' in wall and 'hit.day == day' in wall)
ck('高清池条件', '16x9,16x10,21x9' in wall and '2560x1440' in wall and 'favorites' in wall and 'purity' in wall and '"110"' in wall)
ck('兜底原图path优先', 'item.path ?? item.thumbs?.large' in wall and 'item.thumbs?.large ?? item.path' not in wall)
ck('缓存键v2', 'douyixia_wallpaper_daily_v2' in wall and 'douyixia_wallpaper_daily_v1' not in wall)
ck('壁纸2048三处', home.count('loadThumb(u, maxPixel: 2048)') == 2 and home.count('thumbnailMaxPixel: 2048') == 1)
ck('壁纸路径无828', '828' not in home)
ck('其他缩略图144不动', 'loadThumb(u, maxPixel: 144)' in home and 'thumbnailMaxPixel: 144' in home)
ck('壁纸并行预取', 'withTaskGroup' in hero and 'for u in urls { _ = await' not in hero)
ck('抽2页洗牌', 'pages.count < 2' in wall and 'pool.shuffle(using: &rng)' in wall)
ck('断网用缓存', 'cached()?.items' in wall)
ck('6秒一张', 'Task.sleep(for: .seconds(6))' in hero)
ck('放完循环', 'heroIndex + 1 >= wallpapers.count' in hero and 'heroScrollID = 0' in hero)
ck('手动滑动分页保留', '.scrollTargetBehavior(.paging)' in hero)
ck('海报框尺寸不动', 'let heroH = min(max(contentWidth * 0.78, 260), 420)' in hero)
ck('切割铺满不拉伸', 'image.resizable().scaledToFill()' in hero and 'scaledToFit' not in hero)
ck('无海报视频无新按钮', 'Button' not in hero and 'DDNetflixPreviewLayer' not in hero)
ck('下方页签网格不动', 'homeSectionTabs' in home and 'thumbRows' in home)
ck('只预取当前下一张', '[index, index + 1]' in hero)
failed = [n for n, ok in checks if not ok]
for n, ok in checks: print(('PASS' if ok else 'FAIL'), n)
print(f'{len(checks)-len(failed)}/{len(checks)}')
raise SystemExit(1 if failed else 0)
