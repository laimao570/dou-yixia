<p align="center">
  <img src="maodou/Assets.xcassets/AppIcon.appiconset/icon-1024.png" width="120" height="120" alt="maodou 图标">
</p>

<h1 align="center">maodou</h1>

<h3 align="center">刷抖音也有很多种方式</h3>

<p align="center">
  <a href="https://github.com/laimao570/maodou/releases">下载安装包</a> ·
  <a href="CHANGES-KAI.md">更新日志</a> ·
  <a href="https://github.com/laimao570/maodou/issues">问题反馈 / 提建议</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/iOS%20%2F%20iPadOS-15%2B%20%2F%2026%2B-blue" alt="iOS / iPadOS 15+ / 26+">
  <img src="https://img.shields.io/github/v/release/laimao570/maodou" alt="最新版本">
</p>

iPhone / iPad 原生第三方抖音客户端 · 一套代码双包：猫抖（iOS 26+）/ 猫抖 for iOS15（iOS 15+）· 开源免费 · 非官方

维护者：[**laimao570**](https://github.com/laimao570)

> **使用说明（重要）** 本项目是非官方第三方客户端，与抖音及北京微播视界科技有限公司无任何隶属、合作或授权关系。仓库只发布**未签名 IPA**，需用自己的 Apple ID 或自备证书签名安装；登录信息只保存在你的设备本地，不经过任何第三方服务器。详见文末[免责声明](#六免责声明)。

---

## 🆕 最新版本更新

### `v1.5.6`

一套代码双包同号发布：iOS 26 设备下 `maodou-1.5.6-unsigned.ipa`（猫抖），
iOS 15–25 设备下 `maodou-ios15-1.5.6-unsigned.ipa`（猫抖 for iOS15）。

### 修复

- 评论 @ 未送达：选人存 uid/sec_uid，发送带官方 text_extra mention 实体，对方收到提醒；打 @ 选人不再 @@

- 评论 @ 人物顺序对齐官方朋友列表原序，分页拉全每次刷新，打 @ 呼出

- 视频下滑后评论区还是上一个视频的：评论绑定当前视频 id，切条重置重拉，迟到请求丢弃，关注页评论跟随当前条
- 刷着刷着闪退：长刷内存累积回收，列表/登记表/缓存全部封顶，内存警告先卸可再生缓存
- 卡退重进自动续播卡退前视频：冷启动排除上次会话当前条，不再自己播起来

### 优化

- 发评论卡顿：草稿防抖落盘、资料缓存、上屏无动画

- 悬浮按钮手势界定：移动超阈值优先拖动取消长按，外圈只静止长按呼出，内圈滑外圈保留
- 历史反复点开/返回卡退：全局单预热池防解码叠加，列表页关闭停用预热并取消分页任务

## 目录

- [一、全量功能清单（附入口与用法）](#一全量功能清单附入口与用法)
  - [1. 四种排列与统一视频页](#1-四种排列与统一视频页)
  - [2. 流畅度与播放](#2-流畅度与播放)
  - [3. 消息与群聊](#3-消息与群聊)
  - [4. 智能推荐](#4-智能推荐)
  - [5. 评论、弹幕、直播与搜索](#5-评论弹幕直播与搜索)
- [二、下载、安装与首次启动指南](#二下载安装与首次启动指南)
- [三、从源码自行构建](#三从源码自行构建)
- [四、迭代版本历史](#四迭代版本历史)
- [五、贡献者](#五贡献者)
- [六、致谢、开源协议与免责声明](#六致谢开源协议与免责声明)

---

## 一、全量功能清单（附入口与用法）

### 1. 四种排列与统一视频页

主体还是抖音，只换主页排列。默认布局一，底栏「布局」切换；底栏「首页 / 消息 / 发现 / 我的」。

<table width="100%">
<colgroup><col width="24%"><col width="52%"><col width="24%"></colgroup>
<tr><th align="left" nowrap>功能模块</th><th align="left" nowrap>说明</th><th align="left" nowrap>入口</th></tr>
<tr><td valign="top" nowrap><b>布局一（默认）</b></td><td valign="top" nowrap>大海报 + 缩略图，海报点标题进视频、点其他区域换一条，点封面预览、全屏</td><td valign="top" nowrap>底栏「布局」</td></tr>
<tr><td valign="top" nowrap><b>布局二</b></td><td valign="top" nowrap>双列卡片，一屏多看</td><td valign="top" nowrap>底栏「布局」</td></tr>
<tr><td valign="top" nowrap><b>布局三</b></td><td valign="top" nowrap>单列大卡片</td><td valign="top" nowrap>底栏「布局」</td></tr>
<tr><td valign="top" nowrap><b>布局四</b></td><td valign="top" nowrap>Ins 样式：故事圈 + 大卡片流</td><td valign="top" nowrap>底栏「布局」</td></tr>
<tr><td valign="top" nowrap><b>统一视频页</b></td><td valign="top" nowrap>同一沉浸页，返回停原位</td><td valign="top" nowrap>点任意卡片</td></tr>
<tr><td valign="top" nowrap><b>三频道共用排列</b></td><td valign="top" nowrap>推荐 / 朋友 / 直播同一套</td><td valign="top" nowrap>底栏「发现」</td></tr>
</table>

### 2. 流畅度与播放

<table width="100%">
<colgroup><col width="24%"><col width="52%"><col width="24%"></colgroup>
<tr><th align="left" nowrap>功能模块</th><th align="left" nowrap>说明</th><th align="left" nowrap>入口</th></tr>
<tr><td valign="top" nowrap><b>高刷保活</b></td><td valign="top" nowrap>60–120Hz，发热自动让路</td><td valign="top" nowrap>自动生效</td></tr>
<tr><td valign="top" nowrap><b>预缓存与秒开</b></td><td valign="top" nowrap>缓存秒开，后台预缓存</td><td valign="top" nowrap>设置 → 缓存</td></tr>
<tr><td valign="top" nowrap><b>手势与播放控制</b></td><td valign="top" nowrap>横滑预览 · 双击赞 · 长按加速 · 倍速</td><td valign="top" nowrap>播放页直接操作</td></tr>
<tr><td valign="top" nowrap><b>底部压黑</b></td><td valign="top" nowrap>纯黑底，进度条贴底</td><td valign="top" nowrap>自动生效</td></tr>
<tr><td valign="top" nowrap><b>双内核兜底</b></td><td valign="top" nowrap>AVPlayer / VLC 自动兜底</td><td valign="top" nowrap>自动切换</td></tr>
</table>

### 3. 消息与群聊

<table width="100%">
<colgroup><col width="24%"><col width="52%"><col width="24%"></colgroup>
<tr><th align="left" nowrap>功能模块</th><th align="left" nowrap>说明</th><th align="left" nowrap>入口</th></tr>
<tr><td valign="top" nowrap><b>免打扰不红点</b></td><td valign="top" nowrap>不红点、不横幅，灰角标</td><td valign="top" nowrap>底部「消息」</td></tr>
<tr><td valign="top" nowrap><b>角标对得上</b></td><td valign="top" nowrap>分类入口，看过就消</td><td valign="top" nowrap>消息页顶部入口</td></tr>
<tr><td valign="top" nowrap><b>官方样式</b></td><td valign="top" nowrap>官方布局</td><td valign="top" nowrap>底部「消息」</td></tr>
<tr><td valign="top" nowrap><b>群信息页</b></td><td valign="top" nowrap>成员 · 免打扰 · 置顶</td><td valign="top" nowrap>群聊里点头像 / 群名</td></tr>
<tr><td valign="top" nowrap><b>退出群聊</b></td><td valign="top" nowrap>App 内退出，不跳网页</td><td valign="top" nowrap>群信息页底部</td></tr>
</table>

### 4. 智能推荐

<table width="100%">
<colgroup><col width="24%"><col width="52%"><col width="24%"></colgroup>
<tr><th align="left" nowrap>功能模块</th><th align="left" nowrap>说明</th><th align="left" nowrap>入口</th></tr>
<tr><td valign="top" nowrap><b>原生 + 兴趣重排</b></td><td valign="top" nowrap>原生打底，本机兴趣重排</td><td valign="top" nowrap>设置 → 推荐（默认开）</td></tr>
<tr><td valign="top" nowrap><b>可关可重置</b></td><td valign="top" nowrap>可关可重置，画像存本机</td><td valign="top" nowrap>设置 → 推荐</td></tr>
</table>

### 5. 评论、弹幕、直播与搜索

<table width="100%">
<colgroup><col width="24%"><col width="52%"><col width="24%"></colgroup>
<tr><th align="left" nowrap>功能模块</th><th align="left" nowrap>说明</th><th align="left" nowrap>入口</th></tr>
<tr><td valign="top" nowrap><b>评论与互动</b></td><td valign="top" nowrap>赞 · 藏 · 评论 · 分享好友</td><td valign="top" nowrap>播放页右侧小胶囊</td></tr>
<tr><td valign="top" nowrap><b>弹幕</b></td><td valign="top" nowrap>弹幕显示与发送</td><td valign="top" nowrap>播放页弹幕入口</td></tr>
<tr><td valign="top" nowrap><b>直播</b></td><td valign="top" nowrap>播放 · 发言 · 提醒 · 画质</td><td valign="top" nowrap>底栏「发现」→ 直播</td></tr>
<tr><td valign="top" nowrap><b>搜索与主页</b></td><td valign="top" nowrap>联想 · 热搜 · 历史 · 主页</td><td valign="top" nowrap>搜索图标 / 作者头像</td></tr>
<tr><td valign="top" nowrap><b>话题与屏蔽</b></td><td valign="top" nowrap><code>#话题</code> 点话题搜索，按标签屏蔽</td><td valign="top" nowrap>点标题里的话题</td></tr>
</table>

---

## 二、下载、安装与首次启动指南

支持 iOS / iPadOS **26.0 及以上**。猫抖未上架 App Store，安装包是**未签名 IPA**，需要签名后安装。

### 方式一（推荐 · 软件源自动更新）

复制下方软件源地址，在 AltStore / SideStore 的「Sources → `+`」中添加，之后有新版本会直接提示：

```
https://raw.githubusercontent.com/laimao570/maodou/main/docs/source/maodou.json
```

### 方式二（手动下载 IPA 侧载）

1. 前往本仓库 [Releases](https://github.com/laimao570/maodou/releases) 下载最新未签名 IPA。
2. 用自己的 Apple ID 或自备证书签名安装（AltStore / SideStore / Sideloadly 等均可）。

> 签名过期或证书被吊销（掉签）后 App 会打不开，重新签名安装即可，登录状态和观看记录会保留。不要用网上流传的免费 / 共享证书。

### 首次使用：登录抖音

没登录时点「我的」会自动弹出 App 内登录页。**只有一台手机请用「验证码登录」**：输入手机号 → 获取验证码 → 登录。「扫码登录」必须拿**另一台**已登录抖音的手机对着屏幕扫，截图后在抖音里从相册选图扫是不认的。

不登录也能看推荐、搜索、直播。登录信息只保存在手机本地，不经过任何第三方服务器。

### 常见问题

- **打开就闪退**：签名过期了，重新签名安装。
- **提示「抖音拦截了请求」/ 一直加载**：一般会自动弹出抖音官方验证页，验证通过后自动继续；没弹出来就点页面上的「打开网页版」刷一下，返回后会自动重试。
- **视频黑屏或卡住**：App 会自动重试，并切换到 VLC 内核兜底；仍不行就下滑到下一条。
- **占用空间大**：「更多 → 设置 → 缓存」把预缓存数量调小或关闭，或者点「清除视频缓存」。用流量刷时建议关掉预缓存。

---

## 三、从源码自行构建

需要 macOS + Xcode（工程使用 iOS 26+ / 27.1 API），或直接用仓库自带的 GitHub Actions 云端编译：

```
# 1. 克隆仓库
git clone https://github.com/laimao570/maodou.git
cd maodou

# 2. 生成工程（XcodeGen）
xcodegen generate

# 3. 打开工程编译（未签名）
open maodou.xcodeproj
```

云端编译：仓库 Actions 页手动运行 **Build unsigned IPA**（`workflow_dispatch`），产物为未签名 IPA artifact。本地脚本测试在 `scripts/` 下。

### 原理

**原生直连为主，隐藏网页兜底**。登录、推荐、评论、点赞、收藏、搜索、主页、直播、私信列表和聊天记录，都由 App 自己直接请求抖音接口：请求签名（`a_bogus`）、登录票据签名和设备特征参数在 App 里用 Swift 算好。被抖音要求安全验证时，弹出官方验证页，通过后继续。

后台还挂着一个**看不见的抖音网页**（电脑版 UA）：私信发送、退出群聊等少数原生直发会让登录失效或无原生接口的操作，仍经这个网页在 App 内自动完成，不跳出 App。普通视频用 `AVPlayer`，起不来时自动切 VLC；直播流一律用 VLC。登录信息只存在手机本机。

---

## 四、迭代版本历史

只保留最新版本，完整说明见 [CHANGES-KAI.md](CHANGES-KAI.md) 与 [docs/releases/](docs/releases/)。

<table width="100%">
<colgroup><col width="14%"><col width="86%"></colgroup>
<tr><th align="left" nowrap>版本</th><th align="left" nowrap>内容</th></tr>
<tr><td valign="top" nowrap>v1.4.9</td><td valign="top" nowrap><b>修复</b>：悬浮按钮跟手、按钮重影修复（单层轮廓）、返回键高度统一（以消息页为准）、直播上下滑换台/横竖屏卡顿/退出声音/设置菜单卡顿/小黄车缺失；<b>优化</b>：删手势说明弹窗、底栏拖动更跟手、内核/超分自动档（低清自动超分）</td></tr>
</table>

---

## 五、贡献者

- **laimao570**：项目维护与产品方向。

---

## 六、致谢、开源协议与免责声明

猫抖基于 DouDuo 二次开发，其余开源项目均为借鉴。每个文件对应哪部分见 [NOTICE](NOTICE)。

<table width="100%">
<colgroup><col width="32%"><col width="56%"><col width="12%"></colgroup>
<tr><th align="left" nowrap>项目</th><th align="left" nowrap>在 猫抖中的作用</th><th align="left" nowrap>方式</th></tr>
<tr><td valign="top" nowrap><a href="https://github.com/81199000/DouDuo">81199000/DouDuo</a></td><td valign="top" nowrap>基于此二次开发</td><td valign="top" nowrap>二次开发</td></tr>
<tr><td valign="top" nowrap><a href="https://github.com/Amor5207/douyin-tv">Amor5207/douyin-tv</a></td><td valign="top" nowrap>登录与签名思路借鉴</td><td valign="top" nowrap>借鉴</td></tr>
<tr><td valign="top" nowrap><a href="https://github.com/xianyulolo8/douyin-spark">xianyulolo8/douyin-spark</a></td><td valign="top" nowrap>私信结构思路借鉴</td><td valign="top" nowrap>借鉴</td></tr>
<tr><td valign="top" nowrap><a href="https://github.com/jiajia2222/Moumusic">jiajia2222/Moumusic</a></td><td valign="top" nowrap>流畅度思路借鉴</td><td valign="top" nowrap>借鉴</td></tr>
<tr><td valign="top" nowrap><a href="https://github.com/liuliuya2333/LiLite">liuliuya2333/LiLite（轻哩）</a></td><td valign="top" nowrap>借鉴</td><td valign="top" nowrap>借鉴</td></tr>
</table>

猫抖以 [GPL-3.0](LICENSE) 发布。

### 第三方库声明

- **MPVKit / mpv / FFmpeg**：兜底内核试点（设置 → 播放 → 兜底内核，默认仍为 VLC；mpv 起不来自动回退 VLC，直播间与信息流主力不变）。使用 [mpvkit/MPVKit](https://github.com/mpvkit/MPVKit) 1.1.1 的 **LGPL 版**（mpv 0.42 / FFmpeg n9.1），不含 GPL 版组件；MPVKit、libmpv 与 FFmpeg 均以 LGPL-3.0 发布，对应源码见各上游仓库（MPVKit、mpv-player/mpv、FFmpeg/FFmpeg），构建时由 `scripts/fetch-mpvkit.sh` 下载并校验 SHA-256。双内核与 Anime4K 三档借鉴轻哩（LiLite），封装为自写，未复制其代码。
- **VLCKit**：MobileVLCKit 3.6.0，LGPL，构建时由 `scripts/fetch-vlckit.sh` 下载。
- **Anime4K**：[bloc97/Anime4K](https://github.com/bloc97/Anime4K) v4.0.1 GLSL 着色器，MIT 许可；效率 / 画质两条链为官方 Mode A 结构的手机档位缩放，默认关闭、仅 mpv 兜底时生效、HDR 内容自动关闭。构建时由 `scripts/fetch-anime4k.sh` 下载，上游 LICENSE 随包附带。

### 免责声明

> 本声明说明项目意图与边界，**不构成法律意见，也不能免除法律责任**；它不能替代权利人的授权。

- **非官方、无授权**：本项目是个人学习与技术研究用的第三方客户端，与抖音、北京微播视界科技有限公司及其关联公司**没有任何隶属、合作或授权关系**。「抖音」等名称、商标、图标归其权利人所有，本项目仅作描述性提及，不把官方标识当作自己的品牌，也不代表官方立场。
- **不提供、不存储、不分发内容**：App 只在你自己的设备上展示通过抖音网页接口获取的内容，不搭建内容服务、不缓存分发、不提供下载。视频、图片、音乐、评论、直播流的版权归原作者与平台所有。
- **账号与使用责任**：使用本项目需要你自己的抖音账号登录。请自行遵守《抖音用户服务协议》和所在地法律；**禁止**用于商业用途、批量抓取、刷量、绕过付费或权限、二次分发，以及其他侵害他人权益的行为。账号被限制、数据丢失、设备异常等后果由使用者自行承担。
- **不绕过付费与权限**：本项目不提供会员内容、付费内容、私密内容的解锁能力，也不修改平台返回的权限结果。
- **签名与分发**：仓库只提供**未签名 IPA**，由使用者用自己的 Apple ID 或自备证书签名安装。本项目**不出售、不提供任何证书**，与各证书卖家无合作关系；证书来源、掉签等风险由使用者自行判断。请勿分发已签名安装包。
- **无担保**：软件按「现状」提供，不保证可用性、稳定性、合规性或适用于特定目的；平台接口改版或风控可能导致功能随时失效。
- **侵权处理**：如权利人认为本项目侵犯其权益，请通过 Issue 或仓库公开的联系方式告知，核实后会删除相关内容或停止分发。
- **地区差异**：不同国家和地区对第三方客户端、逆向与接口调用的规定不同；如当地法律禁止，请不要使用或分发本项目。
