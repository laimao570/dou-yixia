import pathlib, re
m=pathlib.Path('dou-yixia/DouyinMessages.swift').read_text()
c=pathlib.Path('dou-yixia/DYConversationCell.swift').read_text()
checks=[
 ('标题20' , '.system(size: 20, weight: .semibold)' in m),
 ('标题行高52', '.frame(height: 52)' in m),
 ('顶部头像50', '.frame(width: 50, height: 50)' in m),
 ('顶部名字11宽56', '.font(.system(size: 11))' in m and '.frame(width: 56)' in m),
 ('顶部间距13', 'spacing: 13' in m),
 ('分类图标30', '.frame(width: 30, height: 30)' in m),
 ('会话头像56', 'compact ? 48 : 56' in c),
 ('名字15', 'size: 15, weight: .semibold' in c),
 ('时间13', 'Text(row.time).font(.system(size: 13))' in c),
 ('预览14', c.count('size: 14')>=2),
 ('行高76', 'minHeight: compact ? 76 : 76' in c),
 ('分隔线80=14+56+10', 14+56+10==80 and 'compact ? 8 : 80' in c),
 ('排列不变三行', 'senderLine' in c and 'contentLine' in c and 'badge' in c),
 ('功能不变好友点击', 'openFriend(p)' in m),
 ('搜索不变', 'messageSearchField' in m),
]
for n,ok in checks: print(('PASS' if ok else 'FAIL'),n)
assert all(ok for _,ok in checks)
# simulate rows visible on 700pt list: old 88 vs new 76
print('visible rows old/new',700//88,700//76)
print(f'{len(checks)}/{len(checks)}')
