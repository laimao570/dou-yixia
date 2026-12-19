#!/usr/bin/env python3
"""第十四轮追加：对方主页收藏页签、三胶囊按钮、右上角特别关注/拉黑静态回归。"""
import pathlib
ROOT = pathlib.Path(__file__).resolve().parents[1]
extras = (ROOT / 'dou-yixia/DouyinExtras.swift').read_text()
more = (ROOT / 'dou-yixia/DouyinBridge+More.swift').read_text()
manage = (ROOT / 'dou-yixia/DouyinBridge+Manage.swift').read_text()

# 三页签胶囊按钮并列，选中实底
assert 'case posts = "作品", likes = "喜欢", collects = "收藏"' in extras
assert 'douyin.author.tab.' in extras and '"collects"' in extras
assert 'background(tab == t ? Color.primary' in extras
assert 'douyin.author.collects' in extras and 'loadCollects' in extras
# 自己主页不改动：保持原文字页签+下划线，不同步胶囊
assert 'background(kind == k ? Color.primary' not in extras
assert '自己主页页签与对方主页同步' not in extras

# 收藏接口防串：与自己的比对、公开收藏夹兜底、不可见提示
assert 'userCollectJS' in extras and 'sec_user_id: secId' in extras
assert 'idsOf(theirs.d.aweme_list) !== idsOf(mine.d.aweme_list)' in extras
assert 'collects/list' in extras and 'myFolderIDs' in extras
assert '收藏列表不可见' in extras
assert 'isSelf ? try await bridge.myList(.collect' in extras

# 右上角菜单：去掉网页版与特别关注，只剩拉黑（第二十六轮）
author = extras[extras.index('struct DYAuthorScreen'):]
assert 'Button("网页版"' not in author
assert '设为特别关注' not in author and '取消特别关注' not in author
assert 'douyin.author.special' not in author and 'douyin.author.block' in author
assert 'confirmBlock = true' in author  # 拉黑二次确认保留

# 特别关注状态只读（写入入口已随菜单移除，死代码已删）
assert 'special_follow_status' in more
assert 'specialFollowUser' not in manage and 'specialStatus' in manage
assert '抖音没有确认，请到对方主页核对' in manage
print('author collects special ok')
