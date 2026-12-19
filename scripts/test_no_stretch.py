import pathlib,re
src={p.name:p.read_text() for p in pathlib.Path('dou-yixia').glob('*.swift')}
allv='\n'.join(src.values())
assert '.resize\n' not in allv and 'videoGravity = .resize' not in allv.replace('.resizeAspect','').replace('.resizeAspectFill',''), 'stretch gravity found'
assert 'scaleToFill' not in allv
for m in re.finditer(r'CATransform3DMakeScale\(([^,]+),\s*([^,]+),', allv):
    assert m.group(1).strip()==m.group(2).strip(), m.group(0)
for m in re.finditer(r'CGAffineTransform\(scaleX:\s*([^,]+),\s*y:\s*([^)]+)\)', allv):
    assert m.group(1).strip()==m.group(2).strip(), m.group(0)
assert '.resizeAspectFill' in src['ShortVideoPlayer.swift']
assert 'scaledToFill()' in allv  # SwiftUI 等比填充裁切
print('no-stretch OK')
