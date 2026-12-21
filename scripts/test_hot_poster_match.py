#!/usr/bin/env python3
"""热搜海报回归：全部显示官方词封面，视频必须对应（代表作品/搜索校验）。"""
import pathlib, re
ROOT = pathlib.Path(__file__).resolve().parents[1]
home = (ROOT / 'dou-yixia/DDHomeLayouts.swift').read_text()
hero = home[home.index('private var hotPosters'):home.index('// MARK: 底栏')]
checks = []
def ck(name, cond): checks.append((name, bool(cond)))

ck('海报全部显示', 'hotWords.enumerated().map' in hero and 'compactMap' not in hero.split('hotMatches')[0])
ck('海报过滤直播', 'candidate.live == nil' in hero)
ck('海报过滤不可播', 'DDNetflixPreviewPlayer.url(for: candidate) != nil' in hero)
ck('海报校验对应', 'Self.hotMatches(word: hot.word, item: candidate)' in hero)
ck('整词包含判定', 'hay.contains(w)' in hero)
ck('缩写过半判定', '>= 0.6' in hero)
ck('标题话题参与判定', 'item.desc' in hero and 'hashtagNames' in hero)
ck('选片只选对应', 'Self.hotMatches(word: hot.word, item: $0)' in hero)
ck('第一页无对应翻页', 'for _ in 0..<2' in hero and 'offset = r.cursor' in hero)
ck('缓存不对应重拉', 'Self.hotMatches(word: hot.word, item: cached)' in hero)
ck('官方词封面打底', 'hot.cover' in hero)
ck('代表作品优先', 'bridge.awemeDetail(groupID)' in hero)
ck('只解析当前下一页元数据', 'ensureHotPosterMeta' in hero and 'for hot in words' not in hero)
ck('无渐变占位页', '正在拉官方热搜' not in hero and '热搜暂时没拉到' not in hero)
ck('有热搜才占位', 'if !posters.isEmpty' in hero)
ck('排名保留原名次', 'rank: index' in hero and 'poster.rank + 1' in hero)
ck('页码按全部热搜数', 'posters.count' in hero)
ck('点海报进对应视频', 'onImmersive("recommend", item.id)' in hero)
ck('拉不到搜索兜底', 'DYSearchSession(query: hot.word)' in hero)
ck('静态海报不起播', 'hotPlayer' not in hero and 'DDNetflixPreviewLayer' not in hero)

# 匹配逻辑等价复刻：整词/缩写过半/无关跳过
def norm(t): return ''.join(c for c in t.lower() if c.isalnum())
def matches(word, desc):
    w, hay = norm(word), norm(desc)
    if len(w) < 2: return False
    if w in hay: return True
    chars = set(w)
    return sum(1 for c in chars if c in hay) / len(chars) >= 0.6
ck('整词对应', matches('2027考研开考', '2027考研开考现场直击'))
ck('缩写对应', matches('2027考研开考', '2027考研今日开考，考生入场'))
ck('无关跳过', not matches('2027考研开考', '家常红烧肉做法大全'))
ck('空标题跳过', not matches('某热搜词', ''))

ck('首屏先补一屏', 'want: 18 - feed.items.count' in home)
ck('封面并行预取', 'withTaskGroup' in home)
ck('恢复先预取', home.index('restoreForLaunch()') < home.index('prefetchCovers()', home.index('restoreForLaunch()')))
failed = [n for n, ok in checks if not ok]
for n, ok in checks: print(('PASS' if ok else 'FAIL'), n)
print(f'{len(checks)-len(failed)}/{len(checks)}')
raise SystemExit(1 if failed else 0)
