#!/usr/bin/env python3
"""第十四轮追加：聊天乱码模板、设置三项、气泡收窄的静态回归。"""
import pathlib, re
ROOT = pathlib.Path(__file__).resolve().parents[1]
im = (ROOT / 'dou-yixia/DYNativeIM.swift').read_text()
chat = (ROOT / 'dou-yixia/DYNativeChatView.swift').read_text()
pop = (ROOT / 'dou-yixia/DYChatOptionsPopover.swift').read_text()
extras = (ROOT / 'dou-yixia/DYChatSettingsExtras.swift').read_text()
msgs = (ROOT / 'dou-yixia/DouyinMessages.swift').read_text()

# 模板：{{n}}/{n} 都替换，参数多来源，填不上返回 nil 隐藏
assert 'renderTemplate' in im and '"{{\\(i)}}" ' not in im
assert 'replacingOccurrences(of: "{{\\(i)}}"'.replace(' ', '') in im.replace(' ', '')
for key in ['params', 'active_users', 'passive_users', 'nickname']:
    assert key in im, key
assert 'guard !hasPlaceholder(out) else { return nil }' in im
# 纯占位符串 {{0}}{{1}}{{2}}{{3}}{{4}} 无参数时必然隐藏：正文路径也走模板
assert im.count('Self.renderTemplate(t, json: o) ?? ""') >= 2
assert 'if !t.isEmpty' in chat  # 空系统行不渲染

# 设置三项
for title in ['查找聊天内容', '聊天背景', '清空聊天记录']:
    assert title in pop, title
assert 'confirmationDialog("清空聊天记录？"' in pop
assert '不可恢复' in pop and '服务端没有提供清空接口' in pop
assert 'clearLocalHistory' in chat and 'dy_chat_cleared_v1_' in chat
assert 'm.createdMS > clearedBeforeMS' in chat  # 轮询不复活
assert 'DYChatSearchPanel' in extras and 'onLocate(m.rowKey)' in extras
assert 'PhotosPicker' in extras and 'presets' in extras
assert msgs.count('onLocate: { key in chatHighlightKey') == 3
assert 'DYChatBackgroundView(conversationID: row.id)' in msgs
assert 'highlightKey: chatHighlightKey' in msgs

# 气泡横向收窄：视频 220->154（70%），文字最大宽 248
assert 'maxSide: 154' in chat and 'maxSide: 220' not in chat
assert 'maxWidth: 248' in chat
print('chat settings extras ok')
