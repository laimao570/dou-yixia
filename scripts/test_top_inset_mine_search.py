import pathlib
m=pathlib.Path('dou-yixia/DouyinMessages.swift').read_text()
h=pathlib.Path('dou-yixia/DDHomeLayouts.swift').read_text()
assert 'private var messageTopInset: CGFloat { DYDuoMetrics.windowSafeTop }' in m
assert '@State private var messageTopInset' not in m
assert 'if mainTab == .mine {\n                // 搜索钮' not in h
assert 'homeFanCluster\n                    .padding(.bottom, barShown' not in h
print('4/4')
