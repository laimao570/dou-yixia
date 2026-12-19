<p align="center">
  <img src="DouDuo/Assets.xcassets/AppIcon.appiconset/icon-1024.png" width="128" alt="dou一下图标">
</p>

<h1 align="center">dou一下</h1>

<h3 align="center">刷抖音，滑得顺一点 · 一种抖音，三种刷法</h3>

<p align="center">
  <a href="https://github.com/laimao570/dou-yixia/releases">下载安装包</a> ·
  <a href="CHANGES-KAI.md">更新日志</a> ·
  <a href="https://github.com/laimao570/dou-yixia/issues">问题反馈 / 提建议</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/iOS%20%2F%20iPadOS-26%2B-blue" alt="iOS / iPadOS 26+">
  <img src="https://img.shields.io/badge/SwiftUI-原生-orange" alt="原生 SwiftUI">
  <img src="https://img.shields.io/github/v/release/laimao570/dou-yixia" alt="最新版本">
  <img src="https://img.shields.io/badge/license-GPL--3.0-green" alt="GPL-3.0">
</p>

面向 iPhone、iPad 与 iPhone Duo 折叠屏的原生 SwiftUI 第三方抖音客户端（iOS / iPadOS 26+ · 开源免费 · 非官方）。

维护者：[**laimao570**](https://github.com/laimao570)

> **使用说明（重要）** 本项目是非官方第三方客户端，与抖音及北京微播视界科技有限公司无任何隶属、合作或授权关系。仓库只发布**未签名 IPA**，需用自己的 Apple ID 或自备证书签名安装；登录信息只保存在你的设备本地，不经过任何第三方服务器。详见文末[免责声明](#七免责声明)。

---

## 🆕 最新版本更新

### `v1.2.4`

**优化**

- bundle ID 改为 `com.douyixia.app`，后续版本都用这个；新身份安装，与旧版并存，需重新签名并重新登录。

---

## ✨ 核心亮点

<table width="100%">
<colgroup><col width="22%"><col width="78%"></colgroup>
<tr><th align="left">亮点</th><th align="left">说明</th></tr>
<tr><td valign="top"><b>三种布局</b></td><td valign="top">Netflix / Bilibili / YouTube，随意切换</td></tr>
<tr><td valign="top"><b>透明玻璃</b></td><td valign="top">全局液态玻璃，通透、字清</td></tr>
<tr><td valign="top"><b>流畅优先</b></td><td valign="top">高刷、预加载，滑动跟手</td></tr>
<tr><td valign="top"><b>真实数据</b></td><td valign="top">官方接口，点赞 / 收藏 / 转发不造假</td></tr>
<tr><td valign="top"><b>消息群聊</b></td><td valign="top">私信、群聊、免打扰齐全</td></tr>
<tr><td valign="top"><b>评论直播</b></td><td valign="top">评论、弹幕、直播、搜索都在一个 App</td></tr>
<tr><td valign="top"><b>软件源更新</b></td><td valign="top">AltStore / SideStore 直接收到新版</td></tr>
</table>

---

## 目录

- [一、全量功能清单（附入口与用法）](#一全量功能清单附入口与用法)
  - [1. 三种排列与统一视频页](#1-三种排列与统一视频页)
  - [2. 流畅度与播放](#2-流畅度与播放)
  - [3. 消息与群聊](#3-消息与群聊)
  - [4. 智能推荐](#4-智能推荐)
  - [5. 评论、弹幕、直播与搜索](#5-评论弹幕直播与搜索)
- [二、界面画廊](#二界面画廊)
- [三、下载、安装与首次启动指南](#三下载安装与首次启动指南)
- [四、从源码自行构建](#四从源码自行构建)
- [五、迭代版本历史](#五迭代版本历史)
- [六、贡献者](#六贡献者)
- [七、致谢、开源协议与免责声明](#七致谢开源协议与免责声明)

---

## 一、全量功能清单（附入口与用法）

### 1. 三种排列与统一视频页

主体还是抖音，只换主页刷视频那块的排列。底栏统一「首页 / 消息 / 发现 / 我的」（搜索圆钮在旁、长按可拖动），顶栏只留左上角界面模式按钮，主页默认为推荐；朋友（关注）与直播在「发现」板块内（微信发现页式两行入口）。每次打开 App 默认 Netflix，本次运行内可从左上角按钮切换到其它排列（设置 → 界面模式是开关：打开左上角才显示切换按钮，关闭则不显示并固定 Netflix）。

<table width="100%">
<colgroup><col width="24%"><col width="52%"><col width="24%"></colgroup>
<tr><th align="left">功能模块</th><th align="left">说明</th><th align="left">入口</th></tr>
<tr><td valign="top"><b>Netflix（默认）</b></td><td valign="top">每日推荐轮播 + 全部缩略图；点封面出预览，点预览全屏</td><td valign="top">主页左上角按钮</td></tr>
<tr><td valign="top"><b>Bilibili</b></td><td valign="top">双列封面卡片，一屏多看几条</td><td valign="top">主页左上角按钮</td></tr>
<tr><td valign="top"><b>YouTube</b></td><td valign="top">单列大卡片，封面、标题、作者一目了然</td><td valign="top">主页左上角按钮</td></tr>
<tr><td valign="top"><b>统一视频页</b></td><td valign="top">三种排列点开都是同一沉浸页，返回停原位</td><td valign="top">点任意卡片</td></tr>
<tr><td valign="top"><b>三频道共用排列</b></td><td valign="top">推荐、朋友（关注）、直播同一套，下拉刷新、滚动加载</td><td valign="top">底栏「发现」</td></tr>
</table>

### 2. 流畅度与播放

<table width="100%">
<colgroup><col width="24%"><col width="52%"><col width="24%"></colgroup>
<tr><th align="left">功能模块</th><th align="left">说明</th><th align="left">入口</th></tr>
<tr><td valign="top"><b>高刷保活</b></td><td valign="top">ProMotion 60–120Hz，发热 / 低电量自动让路</td><td valign="top">自动生效</td></tr>
<tr><td valign="top"><b>预缓存与秒开</b></td><td valign="top">先播缓存秒开，后台预缓存后面若干条</td><td valign="top">设置 → 缓存</td></tr>
<tr><td valign="top"><b>手势与播放控制</b></td><td valign="top">横滑快进带预览、双击点赞、长按加速、倍速、连播、后台播放</td><td valign="top">播放页直接操作</td></tr>
<tr><td valign="top"><b>底部压黑</b></td><td valign="top">底部信息落在纯黑上，横屏不露模糊色带，进度条贴底</td><td valign="top">自动生效</td></tr>
<tr><td valign="top"><b>双内核兜底</b></td><td valign="top">AVPlayer 起不来自动切 VLC；直播用 VLC 解 HEVC</td><td valign="top">自动切换</td></tr>
</table>

### 3. 消息与群聊

<table width="100%">
<colgroup><col width="24%"><col width="52%"><col width="24%"></colgroup>
<tr><th align="left">功能模块</th><th align="left">说明</th><th align="left">入口</th></tr>
<tr><td valign="top"><b>免打扰不红点</b></td><td valign="top">免打扰不进红点、不弹横幅，留灰色角标</td><td valign="top">底部「消息」</td></tr>
<tr><td valign="top"><b>角标对得上</b></td><td valign="top">互动、粉丝、系统、陌生人各有入口，看过就消</td><td valign="top">消息页顶部入口</td></tr>
<tr><td valign="top"><b>官方样式</b></td><td valign="top">消息列表与聊天页为抖音官方布局</td><td valign="top">底部「消息」</td></tr>
<tr><td valign="top"><b>群信息页</b></td><td valign="top">成员、免打扰、置顶；点头像进主页</td><td valign="top">群聊里点头像 / 群名</td></tr>
<tr><td valign="top"><b>退出群聊</b></td><td valign="top">App 内确认后自动退出，不跳网页</td><td valign="top">群信息页底部</td></tr>
</table>

### 4. 智能推荐

<table width="100%">
<colgroup><col width="24%"><col width="52%"><col width="24%"></colgroup>
<tr><th align="left">功能模块</th><th align="left">说明</th><th align="left">入口</th></tr>
<tr><td valign="top"><b>原生 + 兴趣重排</b></td><td valign="top">原生推荐打底，本机按完播、点赞、收藏等信号重排</td><td valign="top">设置 → 推荐（默认开）</td></tr>
<tr><td valign="top"><b>可关可重置</b></td><td valign="top">关掉回纯原生顺序；画像只存本机，可一键重置</td><td valign="top">设置 → 推荐</td></tr>
</table>

### 5. 评论、弹幕、直播与搜索

<table width="100%">
<colgroup><col width="24%"><col width="52%"><col width="24%"></colgroup>
<tr><th align="left">功能模块</th><th align="left">说明</th><th align="left">入口</th></tr>
<tr><td valign="top"><b>评论与互动</b></td><td valign="top">点赞、收藏、评论 / 回复、原生「分享给」好友</td><td valign="top">播放页右侧小胶囊</td></tr>
<tr><td valign="top"><b>弹幕</b></td><td valign="top">弹幕显示与发送</td><td valign="top">播放页弹幕入口</td></tr>
<tr><td valign="top"><b>直播</b></td><td valign="top">原生播放、聊天发言、开播提醒、画质选档</td><td valign="top">底栏「发现」→ 直播</td></tr>
<tr><td valign="top"><b>搜索与主页</b></td><td valign="top">联想词、热搜、历史；喜欢 / 收藏 / 历史；作者主页</td><td valign="top">搜索图标 / 作者头像</td></tr>
<tr><td valign="top"><b>话题与屏蔽</b></td><td valign="top"><code>#话题</code> 点击搜索；按标签屏蔽不想看的</td><td valign="top">点标题里的话题</td></tr>
</table>

---

## 二、界面画廊

<table width="100%">
<colgroup><col width="33%"><col width="34%"><col width="33%"></colgroup>
<tr><th>Netflix</th><th>Bilibili</th><th>YouTube</th></tr>
<tr><td><img src="docs/screenshots/layout-douyin.png" width="100%" alt="Netflix"></td><td><img src="docs/screenshots/layout-bilibili.png" width="100%" alt="Bilibili"></td><td><img src="docs/screenshots/layout-youtube.png" width="100%" alt="YouTube"></td></tr>
</table>

<sub>真机截图，状态栏已裁掉。三种排列点开视频后都是同一个抖音沉浸页。</sub>

---

## 三、下载、安装与首次启动指南

支持 iOS / iPadOS **26.0 及以上**。dou一下未上架 App Store，安装包是**未签名 IPA**，需要签名后安装。

### 方式一（推荐 · 软件源自动更新）

复制下方软件源地址，在 AltStore / SideStore 的「Sources → `+`」中添加，之后有新版本会直接提示：

```
https://raw.githubusercontent.com/laimao570/dou-yixia/main/docs/source/douduo.json
```

### 方式二（手动下载 IPA 侧载）

1. 前往本仓库 [Releases](https://github.com/laimao570/dou-yixia/releases) 下载最新未签名 IPA。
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

## 四、从源码自行构建

需要 macOS + Xcode（工程使用 iOS 26+ / 27.1 API），或直接用仓库自带的 GitHub Actions 云端编译：

```
# 1. 克隆仓库
git clone https://github.com/laimao570/dou-yixia.git
cd dou-yixia

# 2. 生成工程（XcodeGen）
xcodegen generate

# 3. 打开工程编译（未签名）
open DouDuo.xcodeproj
```

云端编译：仓库 Actions 页手动运行 **Build unsigned IPA**（`workflow_dispatch`），产物为未签名 IPA artifact。本地脚本测试在 `scripts/` 下。

### 原理

**原生直连为主，隐藏网页兜底**。登录、推荐、评论、点赞、收藏、搜索、主页、直播、私信列表和聊天记录，都由 App 自己直接请求抖音接口：请求签名（`a_bogus`）、登录票据签名和设备特征参数在 App 里用 Swift 算好。被抖音要求安全验证时，弹出官方验证页，通过后继续。

后台还挂着一个**看不见的抖音网页**（电脑版 UA）：私信发送、退出群聊等少数原生直发会让登录失效或无原生接口的操作，仍经这个网页在 App 内自动完成，不跳出 App。普通视频用 `AVPlayer`，起不来时自动切 VLC；直播流一律用 VLC。登录信息只存在手机本机。

---

## 五、迭代版本历史

只保留最新版本，完整说明见 [CHANGES-KAI.md](CHANGES-KAI.md) 与 [`docs/releases/v1.2.4.md`](docs/releases/v1.2.4.md)。

<table width="100%">
<colgroup><col width="14%"><col width="86%"></colgroup>
<tr><th align="left">版本</th><th align="left">内容</th></tr>
<tr><td valign="top">v1.2.4</td><td valign="top"><b>优化</b>：bundle ID 改为 <code>com.douyixia.app</code>，后续都用这个；与旧版并存，需重新签名并重新登录</td></tr>
</table>

---

## 六、贡献者

- **laimao570**：项目维护与产品方向。

---

## 七、致谢、开源协议与免责声明

以下开源项目让 dou一下成为可能；名单内全部为参考。每个文件对应哪部分见 [NOTICE](NOTICE)。

<table width="100%">
<colgroup><col width="32%"><col width="56%"><col width="12%"></colgroup>
<tr><th align="left">项目</th><th align="left">在 dou一下中的作用</th><th align="left">方式</th></tr>
<tr><td valign="top"><a href="https://github.com/81199000/DouDuo">81199000/DouDuo</a></td><td valign="top">界面与功能思路参考</td><td valign="top">参考</td></tr>
<tr><td valign="top"><a href="https://github.com/Amor5207/douyin-tv">Amor5207/douyin-tv</a></td><td valign="top">原生登录、请求签名 <code>a_bogus</code>、票据签名、设备特征参数思路参考</td><td valign="top">参考</td></tr>
<tr><td valign="top"><a href="https://github.com/xianyulolo8/douyin-spark">xianyulolo8/douyin-spark</a></td><td valign="top">原生私信消息信封结构和命令号思路参考</td><td valign="top">参考</td></tr>
<tr><td valign="top"><a href="https://github.com/jiajia2222/Moumusic">jiajia2222/Moumusic</a></td><td valign="top">流畅度优化思路参考（高刷、状态隔离、预加载）</td><td valign="top">参考</td></tr>
</table>

dou一下以 [GPL-3.0](LICENSE) 发布。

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
