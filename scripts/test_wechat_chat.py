#!/usr/bin/env python3
"""微信式聊天界面口径：绿白气泡/背景图/按住说话/表情/加号面板/玻璃底栏，功能不丢。"""
import pathlib, sys
root = pathlib.Path(__file__).resolve().parents[1]
chat = (root/'dou-yixia/DYNativeChatView.swift').read_text()
comp = (root/'dou-yixia/DYChatComposer.swift').read_text()
bg = (root/'dou-yixia/DYChatSettingsExtras.swift').read_text()
yml = (root/'project.yml').read_text()
compat = (root/'dou-yixia/DDCompatC.swift').read_text()
checks = [
 ('绿气泡', '0.584, green: 0.925, blue: 0.412' in chat),
 ('白气泡', 'Color.white' in chat and 'DYWeChatBubbleShape' in chat),
 ('气泡尖角', 'tail' in chat),
 ('方形头像', 'cornerRadius: 6' in chat),
 ('时间胶囊', 'Color.black.opacity(0.18), in: .capsule' in chat),
 ('背景图全屏', 'scaledToFill' in bg and 'DYChatBackgroundView' in bg),
 ('默认微信灰底', '0.93, green: 0.93, blue: 0.93' in bg),
 ('按住说话', '按住 说话' in comp and 'holdToTalk' in comp),
 ('松开转文字', '松开 转文字' in comp and 'SFSpeechRecognizer' in comp),
 ('识别填入不自动发', 'model.insert(text)' in comp),
 ('表情面板保留', 'DYChatEmojiPanel' in comp and 'composer.emoji' in comp),
 ('加号面板', 'plusPanel' in comp and 'composer.plus' in comp),
 # iOS15：PhotosPicker(16+) 改 DDPhotoPicker（PHPickerViewController 桥接），选图仍走 loadPhoto→sendImage
 ('相册发图保留', 'DDPhotoPicker(onPick: { raw in Task { await loadPhoto(raw) } })' in comp and 'sendImage' in comp and 'struct DDPhotoPicker<Label: View>: View' in compat and 'PHPickerViewController(configuration: config)' in compat),
 ('发送保留', 'model.perform(.send)' in comp and 'composer.send' in comp),
 ('玻璃底栏', comp.count('ddLiquidGlassCircle') >= 1 and 'ddLiquidGlassCapsule' in comp),
 ('语音权限声明', 'NSSpeechRecognitionUsageDescription' in yml),
 ('收起键盘保留', 'hideKeyboard' in comp),
 ('错误恢复保留', 'copyAndRecover' in comp),
]
bad=[n for n,ok in checks if not ok]
for n,ok in checks: print(('PASS' if ok else 'FAIL'), n)
print(f"{len(checks)-len(bad)}/{len(checks)}")
sys.exit(1 if bad else 0)
