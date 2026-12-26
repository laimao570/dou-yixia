# 猫抖 改动说明（Kai 版）

只保留最新版本 **1.6.7**。命名标准：Release 标题「猫抖 版本号」不带改版次数，双包包名 `maodou-版本号-unsigned.ipa`（iOS 26）/ `maodou-ios15-版本号-unsigned.ipa`（iOS 15，猫抖 for iOS15）不带 build 号。更新说明按「修复 / 优化 / 新增」分类。

## 1.6.7
- 更新说明读不到修复（2026-12-26 洋洋截图）：根因是「本次更新内容」只靠联网读 raw.githubusercontent.com 一个地址（国内常读不到/超时），包内明明有同款说明（DDUpdateNotices）却不用，弹窗前预读成功、页面里还要二次联网，第二次失败就显示读不到。修复：当前版本直接用包内说明；新版本多路读取（raw/jsDelivr/GitHub 发行版接口）+本地缓存；预读文字传给页面不二次联网；读不到加重试按钮。升版 1.6.7 build68，说明四处只留最新。本地无 Swift 工具链未编译，真机验更新内容页。
- 大卡数字压缩修复（2026-12-26 洋洋截图点赞 227....）：DDInsCard stat 文字带截断+minimumScaleFactor，操作行挤压时系统先压数字。修复：数字与稍后再看 fixedSize 完整显示、stat layoutPriority(1)、操作行间距 10→8、Spacer minLength 8→4，只挤中间空白。与布局一 previewStat 同口径。右上角搜索同病：homeSectionTabs 搜索文字可截断被页签行挤成省略号点点，改 fixedSize+layoutPriority(1)、页签间距 14→12，搜索二字完整显示。
