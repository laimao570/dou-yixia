# 猫抖 改动说明（Kai 版）

只保留最新版本 **1.6.6**。命名标准：Release 标题「猫抖 版本号」不带改版次数，双包包名 `maodou-版本号-unsigned.ipa`（iOS 26）/ `maodou-ios15-版本号-unsigned.ipa`（iOS 15，猫抖 for iOS15）不带 build 号。更新说明按「修复 / 优化 / 新增」分类。

## 1.6.6
- 界面重叠修复（2026-12-26 洋洋截图）：①大卡标题压下一条作者行——DDStableContent key 不含 desc/尺寸，刷新换批 equatable 跳过重绘、LazyVStack 按旧标题估卡高；key 补 desc/width/height/avatar/publishedAt/live room，标题 lineLimit 3→2 且恒定预留两行高 42pt（空标题占位），卡高不再漂移。②稍后再看挤出右边缘——操作行 spacing18+四键 fixedSize 总宽超 390pt；spacing→10、stat 图标 20→18/间距 3、计数 minimumScaleFactor 0.75 去 fixedSize，稍后再看 layoutPriority 1 完整显示。③故事圈只剩 2 个——关注流第一页仅 2 作者且 ensureLoaded 只为空时拉；fillStoryItems 补拉到 12 作者（最多 4 页、无增长停），补拉中占位圈填到 6 个。④刷新双圈重影——系统 refreshable 转圈与自定义刷新胶囊 ProgressView 叠加；胶囊只留文字。升版 1.6.6 build67，说明四处只留最新。本地无 Swift 工具链未编译，真机验标题/操作行/故事圈/刷新。

- 全面审计（2026-12-26）：修复推荐/App源同批重复id双播、评论/回复/关注同页重复+游标守卫、sectionItems/thumbRows缓存签名全量id、DDStableContent两处key补字段、DYVideoPage等值补bridge/闭包nil性、DYPagerPlaceholder封面、消息页cover双加泄漏、gzip 16MB上限+varint/时长钳制、URL强解包、pump退避封顶、会话/表情去重、DYListPlayer loading标志/closed复位、通知缓存gen守卫、NSCache cost、语音气泡观察者+互斥、scheme handler stopped守卫、聊天rowKey/直播msgID兜底哈希。低风险清单同日全修：cover owner-UUID化（含主页切页）、CachedAsyncImage按key校验、DDLayoutCover task id含流地址、DYSimplePager/关系generation、fillWhole/fillHead无进展与busy封顶、直播分页无新条目停、信息流直播登记DDPlayback、沉浸退出竞态、聊天背景异步缓存、大字体溢出、小缓存上限。
