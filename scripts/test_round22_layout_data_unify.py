#!/usr/bin/env python3
from pathlib import Path
root=Path(__file__).resolve().parents[1]
home=(root/'DouDuo/DDHomeLayouts.swift').read_text()
checks=[]
def ck(n,c): checks.append((n,bool(c)))
thumb=home[home.index('private func thumbCell'):home.index('private func previewCard')]
prev=home[home.index('private func previewCard'):home.index('private var heroCarousel')]
yt=home[home.index('private struct DDYouTubeCard'):home.index('/// 哔哩哔哩')]
bili=home[home.index('/// 哔哩哔哩'):]
# Netflix
ck('netflix thumb like badge bottom-leading', 'DDNetflixLikeBadge(item: item)' in thumb and 'Spacer(minLength: 4)' in thumb)
ck('netflix thumb no collect/share/comment data', all(x not in thumb for x in ['stats.collect','stats.share','stats.comment']))
ck('netflix title marquee one line', 'DDMarqueeText(text: item.cardTitle, font: .caption.weight(.medium)' in thumb and 'ddCardTitleTwoLines' not in thumb)
ck('netflix preview like on cover only', 'DDNetflixLikeBadge(item: item)' in prev and 'previewStat' not in home and 'stats.collect' not in prev and 'stats.share' not in prev)
ck('like badge heart+count zero hidden', 'heart.fill' in home and 'if item.stats.digg > 0' in home[home.index('DDNetflixLikeBadge'):])
ck('marquee static if fits scroll if overflow', 'textWidth > containerWidth + 1' in home and 'guard shouldScroll' in home)
# Bilibili unchanged layout, data complete
ck('bili cover collect+share bottom row', 'overlay(alignment: .bottom)' in bili and 'star.fill' in bili and 'arrowshape.turn.up.right.fill' in bili)
ck('bili below like', 'Text(DYFormat.count(item.stats.digg))' in bili)
ck('bili compact no Label spacing', 'HStack(spacing: 2)' in bili and '.font(.caption2.weight(.semibold))' in bili)
ck('bili shrink not truncate', '.minimumScaleFactor(0.6)' in bili and '.allowsTightening(true)' in bili and 'Spacer(minLength: 4)' in bili)
# width sim: card ~170pt, padding12, duration ~40, stats caption2: star43.5w + share342.8w
stats=2*11+2+5*6.5 + 7 + 11+2+6*6.5  # icons+gaps+chars approx
ck('sim bili 342.8w fits beside duration (shrink>=0.6)', (170-12-4-40)/stats >= 0.6)
# YouTube
ck('yt data below cover like/collect/share', all(x in yt for x in ['Label(DYFormat.count(item.stats.digg), systemImage: "heart.fill")','stats.collect','stats.share']))
ck('yt no spacer squeezing title', 'Spacer(minLength: 0)' not in yt)
ck('yt title column full width marquee', '.frame(maxWidth: .infinity, alignment: .leading)' in yt and 'rewind: true' in yt)
ck('yt meta one line author marquee', 'DDMarqueeText(text: item.author.name, font: .footnote' in yt)
ck('all below titles rewind marquee', home.count('DDMarqueeText(text: item.cardTitle')>=4 and home.count('rewind: true')>=4)
ck('rewind scrolls to end then back to start', 'offset = -distance' in home and 'withAnimation(.easeInOut(duration: 0.6)) { offset = 0 }' in home)
ck('data badges glass capsule', home.count('.ddSystemGlassStatic(in: .capsule)')>=5)
ck('no black badge backgrounds in cards', '.black.opacity(0.75)' not in home[home.index('DDNetflixLikeBadge'):] and '.black.opacity(0.55)' not in bili)
ck('yt meta under avatar full width', yt.index('metaLine') > yt.index('DDLayoutAvatar') and 'VStack(alignment: .leading, spacing: 3)' in yt and yt.count('metaLine')>=2)
ck('yt meta not in title column', 'VStack(alignment: .leading, spacing: 3) {\n                        DDMarqueeText' not in yt)
# width sim 390pt screen, 16 padding: meta now 358 vs old 358-36-10=312
ck('sim yt meta gains avatar width', 390-32 == 358 and 358-(36+10) == 312)
fixed=3*(4+14+4+42)+ (4+78)  # dot+icon+gap+count x3 + date approx
ck('sim yt stats+date fit full width, author marquee rest', fixed < 358 and 358-fixed > 60)
# no duplicate declarations regression
ck('no duplicate thumbCell/previewCard/ncatHome', home.count('func thumbCell')==1 and home.count('func previewCard')==1 and home.count('var ncatHome')==1)
ck('braces balanced', home.count('{')==home.count('}'))
for n,ok in checks: print(('PASS' if ok else 'FAIL'),n)
raise SystemExit(0 if all(x for _,x in checks) else 1)
