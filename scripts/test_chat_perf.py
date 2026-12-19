#!/usr/bin/env python3
"""聊天页卡顿优化回归：布局常量不变 + 性能隔离点都在。"""
import pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent / 'dou-yixia'
chat = (root / 'DYNativeChatView.swift').read_text()
composer = (root / 'DYChatComposer.swift').read_text()
emoji = (root / 'DouyinEmojiStore.swift').read_text()
editor = (root / 'DYChatTextEditor.swift').read_text()
checks = [
    ('气泡行 Equatable 隔离', 'struct DYChatBubbleRow: View, Equatable' in chat and '.equatable()' in chat),
    ('行相等含表情代次', 'emojiGeneration' in chat and 'generation' in emoji),
    ('自己头像只查一次', chat.count('DYAccountStore.shared.accounts.first') == 1),
    ('键盘动画不连发 scrollTo', '.onChange(of: bottomInset) { _, _ in proxy.scrollTo' not in chat),
    ('轮询无新消息早退', 'fresh.allSatisfy' in chat),
    ('落盘后台串行队列', 'saveQueue.async' in chat),
    ('加密图后台解码', 'getAsync' in chat and 'preparingForDisplay' in chat),
    ('表情批量发布', 'var loaded: [String: UIImage]' in emoji),
    ('富文本快路径+缓存', 'guard s.contains("[")' in emoji and 'richCache' in emoji),
    ('表情面板隔离', 'DYChatEmojiPanel: View, Equatable' in composer),
    ('输入框尺寸缓存', 'sizeCache' in editor),
    # 布局不动
    ('行距14不变', 'LazyVStack(spacing: 14)' in chat and 'VStack(spacing: 14)' in chat),
    ('气泡内边距不变', '.padding(.horizontal, 12).padding(.vertical, 10)' in chat),
    ('气泡最大宽260不变', 'maxWidth: 260' in chat),
    ('头像40不变', 'frame(width: 40, height: 40)' in chat),
    ('绿白气泡不变', 'Color(red: 0.584, green: 0.925, blue: 0.412)' in chat),
    ('输入栏44不变', 'minHeight: 44' in composer),
    ('表情面板220不变', 'frame(height: 220)' in composer),
]
bad = [n for n, ok in checks if not ok]
for n, ok in checks:
    print(('PASS ' if ok else 'FAIL ') + n)
sys.exit(1 if bad else 0)
