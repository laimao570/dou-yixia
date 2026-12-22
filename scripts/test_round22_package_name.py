from pathlib import Path
s=Path('scripts/package_unsigned.py').read_text()
assert "'dou-liangxia.app'" in s
assert "info['CFBundleName'] = 'dou-yixia'" in s
assert "info['CFBundleExecutable'] = 'dou-yixia'" in s
assert "douduo-ipa-" not in s
assert 'dou-liangxia-{info' in s
print('package name ok')
