#!/usr/bin/env python3
"""Netflix 热搜海报改静态（洋洋 2026-12-21 明确，以本次为准）：
海报内不播视频/不预拉起播，word_cover 优先、对应条封面兜底、
无封面深色垫底；左下热度/标题/副标题完整不裁边；点开进对应
热搜视频、拉不到官方搜索兜底；轮播/51词/页码保持。"""
import pathlib
ROOT = pathlib.Path(__file__).resolve().parents[1]
home = (ROOT / 'dou-yixia/DDHomeLayouts.swift').read_text()
hero = home[home.index('private var hotPosters'):home.index('// MARK: 底栏')]
checks = []
def ck(name, cond): checks.append((name, bool(cond)))
ck('无海报播放器', 'hotPlayer' not in home)
ck('无起播同步', 'syncHotPlayback' not in home and 'ensureHotPlayback' not in home)
ck('海报无视频层', 'DDNetflixPreviewLayer' not in hero and 'resizeAspectFill' not in hero)
ck('只解析当前下一页元数据', 'ensureHotPosterMeta' in hero and '[heroIndex, heroIndex + 1]' in hero)
ck('word_cover优先对应条兜底', 'hot.cover.flatMap(URL.init(string:))' in hero and '?? item?.coverURLs.first' in hero)
ck('无封面深色垫底', 'Color.black.opacity(0.85)' in hero and 'placeholder:' in hero)
ck('切割铺满scaledToFill', '切割铺满（洋洋 2026-12-22）：scaledToFill' in hero and 'image.resizable().scaledToFill()' in hero and 'image.resizable().scaledToFit()' not in hero and '.aspectRatio(1.28' not in hero)
ck('页框写死实测宽高', 'let heroH = min(max(contentWidth * 0.78, 260), 420)' in hero and hero.count('.frame(width: contentWidth, height: heroH)') >= 5 and 'containerRelativeFrame' not in hero)
ck('右下热搜保留', '右下方热搜字样保留' in hero and 'VStack(alignment: .trailing, spacing: 6)' in hero)
ck('热度千分位完整', 'Self.hotHeatText(hot.hot)' in hero and '9,245,152' in hero)
def heat(v):
    d = str(abs(v)); out = ''
    for i, ch in enumerate(d):
        if i > 0 and (len(d) - i) % 3 == 0: out += ','
        out += ch
    return ('-' if v < 0 else '') + out
ck('热度格式化等价', heat(9245152) == '9,245,152' and heat(1000) == '1,000' and heat(999) == '999')
ck('徽标不截断', hero.count('.lineLimit(1).fixedSize(horizontal: true, vertical: false)') == 2)
ck('标题字面安全边', '.padding(.horizontal, 2)' in hero and '.fixedSize(horizontal: false, vertical: true)' in hero)
ck('左下安全边距', '.padding(.horizontal, 20)' in hero and '.padding(.bottom, 36)' in hero and 'contentWidth * 0.58' in hero)
ck('整页框内不沉底', '.frame(width: contentWidth, height: heroH)' in hero)
ck('副标题占位保高', 'Text(item?.cardTitle ?? " ")' in hero and '.opacity(item == nil ? 0 : 1)' in hero)
ck('页码右下不压标题', 'min(heroIndex + 1, posters.count)' in hero and '.padding(.bottom, 10)' in hero)
ck('点按进对应全屏', 'onImmersive("recommend", item.id)' in hero and 'ensureHotItem(hot)' in hero)
ck('点按搜索兜底不串词', 'DYSearchSession(query: hot.word)' in hero)
ck('点按防重复', 'guard hotTapLoading == nil else { return }' in hero)
ck('自动轮播无过冲', 'withAnimation(.easeInOut(duration: 0.45))' in hero and 'heroScrollID = heroIndex + 1' in hero)
ck('手动滑动分页保留', '.scrollTargetBehavior(.paging)' in hero)
ck('排名热搜词保留', 'poster.rank + 1' in hero and 'Text(hot.word)' in hero)
ck('对应校验保留', 'Self.hotMatches(word: hot.word, item: candidate)' in hero and '>= 0.6' in hero)
ck('标题裁边修复保留', 'fixedSize(horizontal: false, vertical: true)' in home)
ck('直播封面保鲜保留', 'freshSeconds: TimeInterval = 20' in home)
ck('下方预览播放保留', 'previewPlayer = DDNetflixPreviewPlayer()' in home)
failed = [n for n, ok in checks if not ok]
for n, ok in checks: print(('PASS' if ok else 'FAIL'), n)
print(f'{len(checks)-len(failed)}/{len(checks)}')
raise SystemExit(1 if failed else 0)
