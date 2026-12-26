# 猫抖 改动说明（Kai 版）

只保留最新版本 **1.6.5**。命名标准：Release 标题「猫抖 版本号」不带改版次数，双包包名 `maodou-版本号-unsigned.ipa`（iOS 26）/ `maodou-ios15-版本号-unsigned.ipa`（iOS 15，猫抖 for iOS15）不带 build 号。更新说明按「修复 / 优化 / 新增」分类。

## 1.6.5
- 直播去伪造按钮+进入/画面/消息/键盘卡顿（2026-12-26 洋洋，并入1.6.5）：DDInsCard直播原留评论/分享图标（stats套壳0）改为只眼+官方在看人数/正在直播。根因：DYLiveFeed @StateObject chat弹幕逐条发布重算整页分页+邻页；inputFocused无用@State聚焦重算整页；进房同时开评论网页/4线路探测/小黄车进房接口/下一间预加载抢带宽CPU；FLV缓存3s；发言composer loading排队无限等、发送成功收键盘。修复：feed不订阅chat、仅当前页观察（邻页inert占位）、删inputFocused、弹幕300ms合并+人数1s节流、评论网页延900ms/探测延4s/小黄车延2.5s/预加载延3s、缓存FLV1.2s/HLS2s、输入框选择器限定聊天区、排队12s超时明说+refresh、发送保留键盘。真机验进房出画/画面流畅/发消息/键盘呼出。
- 大卡点赞/收藏特效补齐（2026-12-26 洋洋「特效别忘了」，并入 1.6.5）：核对发现沉浸页 DYLikeCollectBurst 齐全（中央弹出粒子→弧线飞入半包围按钮→落地环+按钮弹跳），但布局二大卡 DDInsCard 只有 heart.fill 红/star.fill 黄变色、无落入特效。补 DDCardLikeCollectBurst：加上时大红心/黄星从按钮上方落入（黄星旋转）、8 粒子爆开、落地扩散环、按钮 spring 弹跳，约 0.95 秒自毁，取消不播，不吃点击只 transform/opacity。真机验大卡点赞/收藏特效与计数、取消无特效、滚动中点不卡。
- 布局二大卡操作行点不了+稍后再看（2026-12-26 洋洋截图，并入 1.6.5）：DDInsCard 底下心/评论/星/分享原是纯 stat 展示无 Button。修复：点赞 feed.toggleLike（红心、计数+1 显示口径与已赞去重）、收藏 feed.toggleCollect（黄星）、评论 sheet DYCommentSheet 真面板（.id 绑定条目、ddPresentationDetents 兼容 iOS15）、分享 DDShareLink 系统面板（webURL+shareText 口令）；视频下方操作行右侧新增稍后再看（clock 图标+文字，标题行右侧），走官方 addWatchLater/removeWatchLater，确认成功才翻图标，本地集合 UserDefaults 记状态，列表本体在我的页「稍后再看」官方列表可达。直播卡后改为只留官方在看人数（见下）。DDStableContent key 加入 liked/collected/watchLater 防 equatable 不刷新。真机验四键真生效、稍后再看加入后我的页可见、再点移出。
- 重进自动播旧视频复发（2026-12-26 洋洋，并入 1.6.5）：1.5.5 只排除上次会话当前条，秒开池其余是上次排队预下载的下一批（saveSession 窗口 ±20），缓存索引仍「没看过」；已看名单 2 秒合并写盘+按账号分文件，卡退/被杀/掉登录切 guest 时查不到，seedPool unseen 过滤漏过，首屏自播上次队列第一条。修复 restoreForLaunch：整个上次会话窗口排除出秒开池+整批记已看/markListWatched，已看名单双保险过滤，冷启动只播种一次（两套根视图重复调不再塞回旧池）；池空等 loadMore 新推荐首条上屏，不拿旧条凑秒开（代价：首屏可能等一小会网络）。暖重进：DDPlayback 记进后台时刻，后台>10 分钟回前台不自动续播（停原画面点/滑才播，bgPlay 开时不拦），短暂切回照常续播。日志 DDREENTER cold/warm。真机验：杀掉重进首屏新推荐、久离回前台不自播、短暂切回续播。

### 修复
- 搜索视频点开卡顿/串音/功能乱跳（2026-12-26 洋洋，并入 1.6.5）：根因三处。①串音：搜索层不拿 DDPlayback 遮罩停声（消息/我的都拿），底下推荐页只靠 isCurrent 翻假停播，无缝音频引擎/图文音乐不在那条链上，点开搜索视频两边一起响。修复 openVideo 先 pauseAll(.cover) 硬停并登记层级（播放页 coverLevel 在这一层之上照常播），onDismiss 配对 releaseCover（先 presentsVideo=false 再释放，分栏时底下能正常恢复）。②乱跳/卡顿：DYListPlayer 旧分页整表 LazyVStack 枚举全部搜索结果（越翻越长点开越卡），且同时绑 scrollPosition + DYPagingSpeedBridge snap/realign 两套定位抢位置（DDCompatC 注释明说 behaviorOnly 就是避这场抢位，推荐流早已避开、列表页没跟上），点开深处条目画面与功能乱跳。修复列表播放页统一走 DYFeedPager（只挂当前 ±2 槽、mounted ±1 延后平移、behaviorOnly 单套定位），scrollPos 初值即当前条不再 nil→onAppear 跳位，page 的 isCurrent 用分页器给的 isCurrentItem。③点开那一帧还同步 preloader.update（清主页预热池+建邻条播放器）+整表 noteItemsWatched+loadOlder，和全屏转场抢主线程：挪到转场后 450ms、按当时当前条算、已滑走不重复；markListWatched 改整批一次建索引（原逐条 firstIndex O(n×m)）。布局融合方案待洋洋选，本轮不擅改。诚实标注：本地无 Swift 工具链未编译；真机验搜索点开速度/无串音/上下滑与功能位置、返回搜索再返回推荐声音恢复、分栏点开。

### 优化
- 群聊视频/图文点不开（2026-12-26 洋洋，并入 1.6.5）：根因 DYNativeIM.Body 先判文字——图文卡 aweType=0 且带 text 标题、群视频卡（11054/11055 及 App 分享形状）带 text/description 时整张卡变纯文本气泡无点击入口；通用兜底卡无链接时按钮 disabled 也点不开。修复：作品卡判定前置（800段/11054/11055/10500、image_count/is_slides/awemeType=68、消息类型8带长作品id、长id+封面/标题/aweme_info），封面递归找 aweme_info 嵌套，标题多字段兜底；卡片无 id 点击给可见提示+DDMSGVIDEO tap no-id 日志，不再毫无反应。真机验群聊视频/图文点开。
- 刷新非常慢溯源（2026-12-26 洋洋）：本地 1.6.5 build66（独立副本 ~/workspace/maodou-165，基于 1.6.4，未推送）。根因链：①主页刷新 prepareRefresh want=18、freshTarget=12，loadMore 每轮 maxPages=4、最多再来 4 轮，官方回重复/已看多时串行打最多约 20 页网页接口（每页 count=10，过滤已看/关注/直播后新增常只有几条）才肯换画面；替换后还要 await 补满 36 条才停转圈出提示。②prepareRefresh 先等正在飞的预取最长 5 秒（50×100ms）才开始。③自动模式每轮 loadMore 先打网页、连续两批重复才切 App 源，App 补完还继续网页循环凑 want；已切 App 源下一轮又从网页重来。④App 源超时 20/30 秒+重试，异常时干等。⑤markBatch 逐条加锁+读 UserDefaults 查 scope（刷新记几百条旧 id）、fill 逐条 append 连发 @Published。修复：首批 want 封顶 8、freshTarget 6（一屏）、轮数 2×maxPages2、loadMore 刷新/App 已凑 6 条即停先上屏；主页替换后立即提示+预取封面，补 36 条改后台 Task；等预取封顶 0.8 秒，reset 换代次+loadingEpoch 让旧预取结果丢弃且不堵新一轮、ingestAppFeed 带 epoch 守卫；自动已切 App 源留在 App 源补；fetchFeed 重试 3→2、App 超时 8/12 秒；markBatch 整批一次锁、fill 整批一次赋值；新增 DDREFRESH prepare ms 日志量耗时。不改去重口径（已看/关注仍排除、不把旧批装刷新成功）、不新增板块。诚实标注：本地无 Swift 工具链未编译；真机验下拉/双击/再点推荐刷新上屏速度、后台补齐、自动/App/网页三档，日志看 DDREFRESH prepare ms。

## 1.6.4

### 优化
- 流畅度三处溯源（2026-12-26 洋洋：视频上下滑动不流畅、悬浮按钮滑动到外圈卡顿、评论区展开卡顿）：本地 1.6.4 build65（独立副本 ~/workspace/maodou-164，基于 1.6.3，未推送）。①上下滑：DYFeedPager 预挂 ±1 真页、窗口外占位，换条时 currentID 变化触发父级整树重算，3~5 个 DYVideoPage（闭包/AnyView 每轮新建、无等值隔离）全重算 body——给 DYVideoPage 加 Equatable（item 全等+isCurrent+liked/collected+resume+insets，闭包不参与）并在推荐双界面/列表/关注四处构造点 .equatable()，未变相邻页跳过 body；DYPagerPlaceholder 同样等值隔离。环境变化仍正常刷新，点赞/收藏/进度变化参与比较不会漏更新。②外圈：四处扇形牵引偏移原为各页 @State，手指每移 1pt 整页/整簇重算（消息整表/主页整页/视频簇四项+头像+彩虹环）——新增 DYFanPullBox+DYFanPullReader 隔离盒，逐帧只写盒、只有高亮项小读者叠加牵引，量化 0.5pt；视频/消息/主页/经典底栏四处统一，牵引系数/限幅/高亮判定不变。③评论展开：load() 逐条 insert digged+多次写 @State，呈现动画里反复重算——整批一次赋值（关动画事务）；DYCommentMemory.prefetch 顺手预备首屏 8 个头像下采样。已排查不改：分页收尾曲线/预加载 3 条/弹幕滑动降帧/玻璃静态档此前已优化，本轮不降画质不减预加载。诚实标注：本地无 Swift 工具链未编译，真机验上下滑跟手、外圈牵引、评论展开。

## 1.6.3

### 修复
- 登录老掉溯源（2026-12-25 洋洋问）：本地 1.6.3 build64（独立副本 ~/workspace/maodou-163，基于 1.6.2，未推送）。嫌疑排序：①1.6.2 新增 App 源把网页 sessionid/sid_tt 等登录 cookie 带到模拟小米安卓设备（aid=1128）上用，同一登录同时出现在网页指纹与安卓指纹，抖音易判异设备/异地作废会话——已改 App 源只匿名（仅 store-region 访客 cookie），代价不按账号个性化（MyDouyin 本只实测匿名）；②refreshCurrentSnapshot 以前只看有 sessionid 就每 5 分钟覆盖 Keychain 快照，当前 cookie 串成别的账号/访客时会盖掉好快照——已加 uid_tt 身份核对，不一致跳过；③自动恢复冷却 1 小时太长且过期 cookie 灌入假装成功——冷却改 10 分钟、过期过滤并记日志；④DYSessionWatch 新增 sessionid 轮换指纹日志（哈希不记原值）区分被清/被换。已排除：缓存清理只清 Disk/Memory/FetchCache 不动 cookie；后台网页 logout 已有内容规则拦截；Keychain 快照+自愈已在。签名安装换 bundle/证书会丢 Keychain 与网站数据属系统行为。诚实标注：服务端是否作废、哪条链路触发，无真机日志（DDSESSION/DDACCOUNT/DDAPPFEED）不能断定；本地无 Swift 工具链未编译。

## 1.6.2

### 新增
- App 推荐协议层移植（2026-12-25 洋洋批准「现在开始移植App协议层」）：基于 1.6.1 独立副本 ~/workspace/maodou-162，1.6.2 build63，本地未推送、不干扰 1.6.1 编译。新文件 maodou/DDAppRecommend.swift（借鉴 margbug01/MyDouyin opendy 机制，Apache-2.0，致谢已有，Swift 重写未抄代码）：匿名设备注册（log.snssdk.com/service/2/device_register/，tt 信封 AES-128-CBC+sha512+gzip，档案只存本机 UserDefaults）；App 签名 X-Gorgon 0404/X-Khronos/X-Ladon/X-Argus 551（Simon-128/256+SM3+AES-CBC）/X-SS-STUB；POST api3-normal-c.amemv.com/aweme/v2/feed/ aid=1128，Protobuf 解码（字段号同抖音 41.6.1 Wire 表，复用 DYLivePB 读取器）；FeedSession pull_type 0 冷启动/1 刷新/2 续拉、recent_gids/show_ids 保最近 50 条、last_req_id/cursor、会话内去重、换登录账号重置会话；登录 cookie（sessionid/sid_tt 等白名单）随请求带上；映射 DYAweme 选档口径与网页源 mapA 一致（dash/ByteVC2 排除、弱网档、重定向优先、gears/playFast/playSaver、图文实况、直播卡无 HLS/FLV 丢弃），回 DYFeedModel 同一套 allowedRecommendations+unseen（不混关注、已看去重、直播/广告开关）；空批最多续拉 4 页凑批，传输/429/5xx 重试一次，异常回网页+提示。诚实标注：MyDouyin 只实测匿名会话，登录个性化未验证；抖音要求验证（2154/10000）时无验证页只能稍后重试；清晰度多 H.265。本地无 Swift 工具链未编译，签名算法用 Python 镜像对 SM3 标准向量与参考实现逐项核对，真机待验：选 App 源能刷出、重复是否减少、登录个性化、验证拦截、播放档。

## 1.6.1

### 修复
- 私信「暂不支持的消息类型」（2026-12-25 洋洋截图）：根源 DYNativeIM.Body 只认文字700/表情500段/图片2701-2704/视频卡800段/11054-55/10500/100140 等，语音（url_list douyin-user-audio-file/*.mpeg）、位置（poi_name/poi_address）、链接/名片/文件卡、content 嵌套字符串化 JSON 等不在表里且兜底字段没命中就整条 unsupported 占位。1.6.1 build62 本地（独立副本 ~/workspace/maodou-161，基于 1.6.0，不干扰其编译推送）：嵌套 content/data/payload 摊平；通用兜底递归抽链接/标题/封面——语音气泡点按播放（AVPlayer+时长）、位置/链接/文件/名片卡标题封面可点开、图片/表情变体、未知分享文本/封面；会话预览与聊天搜索同步。截图那几条具体 aweType 无样本不能断定（日志 DDIMTYPE 有 type/awe/keys），需真机装上看是否还原、语音能否播。本地无 Swift 工具链未编译。

## 1.6.0

### 优化
- 默认融合首页去掉动态海报块（2026-12-25 洋洋截图标记故事圈下方黑色海报视频）：insList 不再渲染 heroCarousel，海报下滑沉浸随之去掉，故事圈+五板块+大卡流保留，布局一 ncatHome 海报保留；布局二副标题改「故事大卡」。本地未推送、真机未验证。

### 新增
- 推荐备用数据源（2026-12-25 洋洋主聊 Feed「试试」）：读 MyDouyin v0.4.12 实现——App 推荐走抖音 App 端 aid=1128 推荐流（opendy SDK：匿名设备注册、App 签名 X-Gorgon/X-Argus/X-Ladon、POST /aweme/v2/feed/ Protobuf、FeedSession pull_type/recent_gids 防重复），与网页流分开，网页重复时换刷。猫抖本地 1.6.0 build61（独立副本 ~/workspace/maodou-160，未推送，1.5.9 编译不受干扰）：不新增板块，DDRecommendSource 自动/网页/App 设置手动选，DDWebFeedHealth 连续两批新增占比<25% 判定网页重复自动切 App 源，ingestAppFeed 与网页同一套 allowedRecommendations+unseen（不混关注、已看去重），App 异常回网页+提示。**协议层未移植**：opendy 约 2400 行 Go（签名/注册/Protobuf/模型转换），盲移植 Swift 无本地编译验证大概率翻车，fetchAppFeed 目前诚实报错回落网页；需单独一轮移植+真机验证后才真正启用。借鉴署名 README 致谢加 MyDouyin。

## 1.5.9

### 优化
- 融合A做进默认首页（2026-12-25 洋洋选定）：1.5.8 融合只在布局二且冷启动强制回布局一、布局入口藏底栏，第一眼看不到。改 resetForLaunch 冷启动直接布局二（ins），各 @AppStorage 默认/解析失败回退同步 ins，设置关界面模式固定布局二；布局一保留底栏「布局」可切，本次运行内切换有效、下次打开回融合首页。channelContent 两布局常驻 homeScroll，板块空/加载只在海报下方提示（insList 内空状态+重试），故事圈/海报/五板块页签不被整页空状态吞掉；故事圈关注流加载中加骨架占位。说明只留最新 1.5.9 build60。真机未验证（冷启动首屏、海报下滑与下拉刷新手势竞争）。

## 1.5.8

### 优化
- 去掉原布局二和布局三、原布局四改名布局二（2026-12-24 洋洋）：DDHomeLayout 只留 douyin（布局一）/ins（布局二，原四），删 youtubeList/bilibiliGrid 与 DDYouTubeCard/DDBilibiliCard；底栏布局菜单 allCases 自动只剩两项，设置亮点改两种布局，冷启动 resetForLaunch 默认布局一，旧存档 bilibili/youtube rawValue 解析失败回退布局一。说明只留最新 1.5.8 build59。

### 新增
- 顶部五板块（2026-12-25 洋洋：按 MyDouyin 布局）：查 margbug01/MyDouyin 源码 dyChannels 为推荐/App推荐/精选/关注/关注直播/直播/历史/我的，洋洋只要五板块。DDHomeSection 改 recommend/picks/follow/followLive/live，两布局同口径，朋友板块去掉、关注不再剔互关；精选 bridge.picksFeed 走官方 POST /aweme/v2/web/module/feed/ module_id=3003101（MyDouyin Picks 同口径，借鉴机制未抄代码），关注直播复用 fetchFollowLive 时间线，点开整间交接。真机未验证。
- 布局融合A（2026-12-25 洋洋选定）：布局二故事圈下复用布局一动态海报 heroCarousel（随机小画幅横屏完整画面、点标题进视频/点其他换一条），海报 simultaneousGesture 纵向占优下滑>72pt openHero 整条交接进布局一沉浸全屏、一次拖动只开一次，返回主页常驻回布局二原位（沉浸内上滑仍切下一条，不抢）；syncHeroPlayback 两布局共用且与卡片预览互斥，刷新两布局都换海报，iPad 海报宽封顶760。只留布局一/二。真机未验证（下滑与下拉刷新/滚动手势竞争需实测）。

## 1.5.7

### 修复
- 历史反复进出卡退深修（2026-12-24 洋洋视频：历史反复点开同一条/返回，问题依旧，1.5.5 单预热池未根治）：深挖——DYPagerWindow 注释写窗口挂载，代码却是 LazyVStack 全表建页，历史整表每条一个 DYVideoPage（PlayerPage+DYDanmakuModel+音频控制器各一份），Lazy 回收不保证及时、fullScreenCover 返回时 onDisappear 不保证逐页触发 teardown，播放器/解码会话/弹幕任务随进出次数叠加；DYListPlayer 关闭只关预热池，音频引擎/预解码/边下边播登记等各页自己收。改：DYPagerStack 真窗口挂载（当前±1 真页面、±3 封面占位、其余黑占位，关注流同口径）；DYListPlayer onDisappear 硬拆 DDAudioEngineHub.pauseAll+DDAudioPreloadPool.clear+DYStreamStore.scheduleTrim；我的/搜索点开 guard open==nil 防重入叠开。真机未验证（需历史反复进出十次以上实测）。说明只留最新 1.5.7 build58。

## 1.5.6

### 修复
- 评论@未送达（2026-12-24 洋洋：猫抖发@评论未送达、官方发正常）：溯源——@面板点人只往草稿拼「@昵称 」纯文本，DYFriend 根本没存 uid（atlist JS 只取 name/avatar/secUid），原生与网页两条 publish 路径 text_extra 恒 '[]'，服务端把 @ 剥掉只剩纯文本、对方无提醒；打 @ 呼出面板再点人还会拼成 @@昵称。改：atList/following JS 带 uid（id_str 优先防大整数丢精度）、DYFriend.uid、面板 draftMentions 存实体（删昵称自动撤实体、发送清空、重发/改一改带回）、DYCommentMention.textExtraJSON 按最终正文 UTF-16 位置组 start/end/type:0/user_id/sec_uid 四件套，原生 DYNative 与网页 publishJS 两路都带。真机未验证（需 @ 一人确认对方收到）。
- 评论@顺序（2026-12-24 洋洋：@后上方人物顺序与官方不匹配）：溯源官方 familiar/atlist 本就是互关/最近互动在前的朋友列表，本地问题在只拉第一页20个、friends 非空永不刷新、拿不到时拿评论区作者凑数。改 count 50+分页4页保序去重、每次打开刷新（旧列表先显示）、删评论区凑数、打 @ 呼出。真机未验证。
- 评论串视频（2026-12-24 洋洋：视频下滑后，评论区还是上一个视频的）：根因三处——①DYCommentPanel 状态（items/cursor/hasMore/楼中楼）不绑视频 id，面板身份不变的入口（底部 sheet 无 .id）切条后旧评论整表保留，load 只 append 不重置，hasMore=false 时更不再拉；②上一条 fetchComments/fetchReplies 迟到回来无校验直接 append 进当前列表，且 onDisappear 存记忆用新 aweme.id 把旧评论存到新视频名下污染缓存；③关注页（上游界面）followCommentItem 只在打开评论时赋值，评论开着下滑不跟随。改：面板 boundAwemeID 绑定、aweme.id 变化先按旧 id 存记忆再整表重置（回复目标/草稿/楼中楼/点赞/翻译一并换绑）并按新视频 load，load/loadReplies 捕获 targetID+代次迟到整批丢弃，saveCommentPosition 按 boundAwemeID 存；DYCommentSheet 加 .id(aweme.id) 与侧栏/内嵌口径一致；关注页 followCurrentID 变化且评论开着时 followCommentItem 跟随当前条。说明只留最新 1.5.6 build57。
- 刷着闪退（2026-12-24 洋洋）：无崩溃日志，溯源长刷内存累积——推荐 items 只增不减（分页器/网格/loadMore 全线性变贵）、DYStreamStore items/entries/playhead/buffered 只删磁盘不删内存登记、DYReadiness/DDAudioPreloadPool/预热 retried 无上限、图片缓存128MB+封面缓存无cost上限、进度字典全量保留，叠加播放器缓冲到系统上限被杀。改：DYFeedModel.trimHistory 超220条裁当前身后80条以前历史（saveSession 调用，liked/collected/进度同步裁）、DYStreamStore.trim 同步回收内存登记（留忙碌/当前/下一条+最近40份）、DYReadiness 封顶300、音频预解码封顶4、retried 随窗口过滤、图片缓存80MB/180张+封面8MB/60张、内存警告先卸图片/音频预解码/直播暖机并触发边下边播清理保当前播放。真机未验证。
- 卡退重进自动续播（2026-12-24 洋洋：卡退重进还会自己播放卡退前的视频）：溯源——saveSession 每5秒/换条把当前条存 feed-session.json；restoreForLaunch 虽不恢复旧会话条目（签名地址403），但启动秒开池 pendingSnapshot 取缓存里「没看过」的条目，卡退前当前条的 markWatched 在 focusCurrent 里延迟450ms才记、崩溃即丢，索引里仍是没看过，于是被排到第一条自动播。改：restoreForLaunch 冷启动读 DYFeedSession.currentID 排除出秒开池并 mark 已看+markWatched，首屏播新推荐。真机未验证。

### 优化
- 发评论卡顿（2026-12-24 洋洋）：根因草稿每敲一字整表JSON写UserDefaults、publishComment 每次先 selfProfile 多一请求、上屏/清空/收键盘同帧动画叠加。改草稿400ms防抖、selfProfileCache（换号清）、上屏清空同帧无动画。真机未验证。
- 悬浮按钮手势界定（2026-12-24 洋洋：想拖动结果呼出外圈）：根因滑选钮未判定阶段滑出12pt即进扇形滑选（1.4.9内圈滑外圈口径），与拖动移位抢手势。改 DYSearchGestureView 未判定统一判定：移动>10pt立即判拖动移位、取消长按计时（generation+1防迟到），整段位移一次写回后1:1跟手；外圈只按住不动满holdDuration呼出（视频0.15/消息0.18/默认0.22统一放宽到0.28秒，拖动起手停顿不再误触），展开后内圈滑外圈高亮松手触发保留，滑出170pt转移位保留。无障碍提示同步。真机未验证。
- 历史反复进出卡退（2026-12-24 洋洋视频：我的→历史点开/返回三次，第三次返回网格后退桌面）：根因——主页预热池（当前+3条解码会话）还占着，列表播放页又新建 DYPreloader 再开一套，反复进出叠加；且列表页 onDisappear 只 clear，迟到的 giveBack/分页 loadMore 回调仍可把播放器/数据塞回已销毁页面。改：DYPreloader 全局单活跃池注册表（新池 update 时清旧池，旧池可重建）、close() 停用后 update/giveBack 拒绝；DYListPlayer 关闭置 closed、取消分页任务、preloader.close()。作品/喜欢/收藏/历史/作者/搜索共用 DYListPlayer 一并覆盖。真机未验证。

## 1.5.4

### 修复
- 去掉抓娃娃刷/爪爪下拉/猫尾巴扫屏（2026-12-23 洋洋：都没有看到）：删 DDCatPlay.swift 及主页覆盖层、切条扫屏、设置→播放三开关，不留残留；保留推荐去重、红心黄星、彩虹环。
- 推荐重复（2026-12-23 洋洋：推荐每次推送的都是重复的）：根因三处——①prepareRefresh 只排除当前列表不含候选池，池里旧条刷新后又回来；②官方回的全是当前条时兜底把同一批原样放回装刷新成功；③去重名单只记划到过的条目，网格展示过没点开的不记。改：loadMore 新条整批 markBatch 记入 DYSeenHistory 跨刷新/重启保留（每账号5000条），prepareRefresh 排除列表+候选池并标记、续拉轮次2→4凑新批、删同批兜底（真无新条如实为空调用方保留画面提示），seedPool 缓存过滤已看，replaceRecommendations 列表+池统一去重。说明只留最新 1.5.4 build55。

## 1.5.3

### 修复
- 换视频后彩虹环沿用上条进度（2026-12-23 真机视频）：根因 DDMenuProgress 不绑条目，旧页时间回调闭包捕获旧 PlayerPage（isActive=true）切条后继续发布、新页回调捕获 isActive=false 不发布。改彩虹环绑定当前条目 ID：claim 切条立刻归零换绑，update 带 ID 旧条迟到进度拒收；isActive initial+id 变化 claim，进度改 onReceive clock/seekBox 用当前视图发布；分母实测未到用接口整条时长。沉浸/列表/布局四共用 PlayerPage 同口径。说明只留最新 1.5.3 build54。

### 新增
- 点赞红心/收藏黄星落入动作（洋洋定）：DYLikeCollectBurst 中央弹出爆开粒子后弧线飞入右侧点赞/收藏按钮（半包围菜单展开位：点赞正上方、收藏左下方），落点由整簇布局锚+页面锚+悬浮菜单拖动存位算出（几何 frame 不含拖动 offset 须叠加），量不到锚走右下兜底；落入时该按钮单独弹出露计数、红/黄描边、落地弹跳（landingIndex，只露脸不吃点按免误触取消），拖尾小图标同弧线跟飞，落入扩散环；两套视频页（沉浸/列表/布局四点开）一致，只在 liked/collected false→true 播、取消不播，约0.9秒自毁不逐帧刷页。


## 1.5.1

### 修复
- 推荐过滤已关注（2026-12-23 洋洋：视频推荐不要有我的关注混进来，我的关注放到关注里就行）：allowedRecommendations 统一入口过滤已关注作者（三布局网格/沉浸/海报/缓存/候选池全覆盖，关注页独立列表保留）；判定 DYFollowStateStore 本地同步状态优先（App 内关注/取关立刻生效、已加载列表 purge 保留正在播一条），其次接口真实字段 author.follow/special 与直播 ownerFollow。
- 悬浮按钮彩虹环进度对不上（2026-12-23 真机；洋洋澄清不要下面的进度条、是悬浮按钮进度条，底部进度条 UI 不存在/未恢复）：根因三处——①时长口径不一：头部缓存/分段文件 item.duration 是段长，时间观察器无条件采纳覆盖接口整条时长，进度环/HUD 按段长算飞快走满。改 adoptDuration 统一口径（候选<整条80%不采纳，AV/VLC/mpv/beginSeek 全走它）。②进度位置取独立音频引擎 currentMediaTime（听到的位置，含延迟扣除/锚点漂移）与画面差一截；改画面时间轴，拖动锚点同步画面优先。③seek 容差±0.5s 落地不对齐、循环重播停片尾、彩虹环拖动补间慢半拍；改落地立刻对齐真实位置、循环归零、拖动中环不补间跟手。增强版已作废撤销，本版只含进度修复。说明只留最新 1.5.1 build52。

## 1.4.10

### 修复
- 历史错位/快进/无声（2026-12-23 真机）：历史重复条目致 ForEach 身份冲突、firstIndex 恒落首个重复项；DYAwemeDedupe 网格/分页模型/播放器统一去重同下标。列表页未提交 DDAudioFloor 且 seek 激活通知无人接、duration=0 时 beginSeek 直接返回；补 commit+ensureActive、激活通知、时长从播放器补齐。说明只留最新 1.4.10 build51。

## 1.4.9

### 修复
- 液态玻璃恢复+内圈滑外圈+全局卡顿（2026-12-23 真机反馈）：①1.4.8 去重影把非 hero 玻璃全改静态平涂，折射高光没了、档位差太小切换像没反应。改真玻璃只给数量受控悬浮层（胶囊/悬浮圆钮/扇形展开/菜单钮，glassEffect clear/regular 折射），真玻璃自带边缘不再叠描边=单轮廓无重影；底衬减薄四档拉开（媒体面 0.22/0.34/0.46，透明零底衬、常规靠 regular 雾面），带字卡片面板仍静态零采样保滚动。②内圈滑外圈：预跟随逐事件写状态整簇重绘+滑过3pt判移位取消长按扇形不展开+进滑选弹回。改滑选钮未判定零写入、滑出12pt立即展开滑选、拖出170pt转挪位；牵引0.55限幅18磁吸。③滑选性能隔离：没高亮不写偏移状态（四处扇形），高亮量化1pt直写。审计：0.1s探针仅DEBUG、彩虹环已CA隔离、玻璃调用47处真采样同屏个位数。
- 说明同步只留最新 1.4.9 build50。

## 1.4.8

### 修复

- 按钮重影全扫修复（2026-12-23，洋洋：所有按钮都有搜索钮毛病）：根因中央玻璃组件 DDGlassRefractionEdge 三层描边（5pt 折射带+2.2pt 渐变边+1pt 外边）+ 透明档额外 1pt 描边 + iOS15 额外 0.5pt + glassEffect(.identity) 高光边 + hero 阴影，同一轮廓多层叠加。改单层 1pt 渐变描边、删额外描边、非 hero 不用 identity、hero 真玻璃不叠描边阴影。覆盖全部 105 处玻璃按钮/胶囊/输入框调用（23 文件，含聊天页返回/语音/输入框/表情/+），功能不变、零新增采样

- 悬浮按钮跟手修复：视频/消息/主页悬浮钮落指即 1:1 跟随，不再慢半拍、抖着追；扇形滑选高亮项全量牵引跟手（根因：拖动位移在按钮自身坐标系里量，按钮移动把读数吃掉；改窗口固定坐标 + 落指预跟随）
- 主页/经典底栏扇形滑选补上高亮牵引（原来没传牵引位移）；视频/消息牵引限幅 18→30 且不再打六折
- 返回键高度统一（以消息页「全部互动」为准：44pt 圆钮、左 12、顶 = 安全区 + 3，立 DDBackButtonMetrics）：互动视频打开页返回钮原被系统导航栏顶低一截（容器安全区含导航栏），改 offset 抵消落回基准；作者主页/搜索/关系列表/网页/聊天顶栏/消息根页/沉浸返回首页同步同一基准。系统导航栏返回（设置子页）由系统定高、直播间右上关闭钮非左上返回，均不在此列

- 直播三项（2026-12-23）：①上下滑无内容更换——分页停稳回报 scrollID 晚于手势 600ms 清理、且只认相邻一页，真换台被误判钉回原间；改认竖滑后 2.5 秒窗口、不限页距，键盘锁只看实际遮挡高度。②横屏回竖屏卡顿——旋转时预加载下一间的第二路解码整窗重排；旋转即放掉预加载并抑制 2 秒，稳定后自动恢复。③退出仍有声音——leaveRoom 非关注路径只改 entered 不停播、关注路径还把恢复预览间播起来；改退出即静音停播+放预加载+关弹幕网页，重进时音量恢复

- 直播设置菜单卡顿+小黄车缺失（2026-12-23）：①「…」原是系统 Menu 大玻璃面板，压在直播视频上实时采样，弹幕/人数高频刷新又触发整面板重绘；改自绘不透明实底+单描边面板（零采样），功能项全保留（清屏/横屏/弹幕三开关/静音/后台播放/清晰度胶囊/分屏整屏/重新连接/官网互动），点外关闭、换房/退出自动收。②小黄车：列表数据常不带电商字段、合并播放房间时 product 被丢弃（init(playback:) 未传）、解析只认 product_id+title；改合并保留 product、五处 JS 解析扩宽字段（goods_id/product_name 等+任意 JSON 字符串展开）、进房回包原生深扫 extractProduct、进房/换台后无商品自动补拉进房接口挂上，真实数据才显示。③右方横屏按钮去掉：删右侧居中横屏钮 overlay 及 landscapeButton/inset/avoidsRail 死代码，不留空位；设置面板「横屏观看/退出横屏」保留

### 优化

- 底部胶囊拖动更跟手；删掉首次手势说明弹窗，不再打扰（双指手势功能保留，设置里照常可调）
- 底部胶囊/边缘唤出拖动阈值 4→2pt，滞后衰减更快，判定阈值不变

- 内核/超分优化（2026-12-23，洋洋：优化一下暂时不删）：兜底内核新增「自动」并设默认（未手动选过时 mpv 优先接管、6 秒看门狗回退 VLC；手动 VLC/mpv 尊重原选择）；Anime4K 新增「自动」并设默认（mpv 播放先挂效率链，尺寸已知后短边>720 高清摘链，HDR/低电量/过热关）；手动效率/画质时 ≤720p 当前页主动走 mpv 超分（quality 解析档位，头部缓存/接续/PiP 连播/清屏不切，高清仍 AVPlayer），让超分可感知；设置两行加展开说明写清生效条件。未把超分覆盖 AVPlayer 主力/直播（需换渲染管线，大改不硬上）
