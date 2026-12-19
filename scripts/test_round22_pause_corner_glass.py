#!/usr/bin/env python3
"""第二十二轮追加：暂停/播放钮与角落按钮外圈同款玻璃。"""
import pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
def read(p): return (root/p).read_text()
checks=[]
def ck(name,cond): checks.append((name,bool(cond)))
sv=read('dou-yixia/ShortVideoPlayer.swift'); home=read('dou-yixia/DDHomeLayouts.swift')
feed=read('dou-yixia/DouyinFeedView.swift'); live=read('dou-yixia/DouyinLiveRoom.swift')
land=read('dou-yixia/DYLiveLandscape.swift'); ind=read('dou-yixia/DYOfflinePlaybackIndicator.swift')
ck('center play glass both branches', sv.count('72 * ui')>=4 and sv.count('.ddSystemGlassStatic(in: .circle)')>=2)
ck('no bare white play triangle', 'play.fill").font(.system(size: 52' not in sv)
ck('play icon high contrast', 'play.fill")\n                                .font(.system(size: 30 * ui' in sv)
ck('speed button glass', '.background(.black.opacity(0.45), in: .capsule)' not in sv)
ck('mode button static outer glass', '左上模式钮与扇形外圈同款' in home)
ck('preview play+mute glass', 'Circle().fill(.black.opacity(0.45))' not in home and 'Capsule().fill(.black.opacity(0.5))' not in home)
ck('refreshing pill glass', 'Capsule().fill(.black.opacity(0.55))' not in home)
ck('discover back glass', feed.count('.ddSystemGlassStatic(in: .circle)')>=1)
ck('comment viewer close glass', 'Circle().fill(.black.opacity(0.4))' not in feed)
ck('live corner buttons glass', 'black.opacity(0.28)' not in live and 'black.opacity(0.28)' not in land)
ck('seek HUD text on glass', '.foregroundStyle(DDPalette.textPrimary)' in ind)
theme=read('dou-yixia/Theme.swift')
ck('global glass button helper', 'DDGlassButtonModifier' in theme and 'func ddGlassButton()' in theme)
import glob
allswift=''.join(pathlib.Path(f).read_text() for f in glob.glob(str(root/'dou-yixia/*.swift')))
ck('no bordered buttons left', 'buttonStyle(.bordered' not in allswift)
ck('glass buttons used globally', allswift.count('.ddGlassButton()')>=20)
ck('options chips glass', 'black.opacity(selected' not in read('dou-yixia/DYVideoOptionsPanel.swift'))
for name,ok in checks: print(('PASS' if ok else 'FAIL'),name)
sys.exit(0 if all(o for _,o in checks) else 1)
