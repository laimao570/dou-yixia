# dou一下 改动说明（Kai 版）

只保留最新版本 **1.2.4**（第二十七轮）。命名标准：Release 标题「dou一下 版本号」不带改版次数，包名 `dou-yixia-版本号-unsigned.ipa` 不带 build 号。更新说明按「修复 / 优化 / 新增」分类。

## 第二十七轮（1.2.4）

### 优化

- **bundle ID 改 com.douyixia.app（洋洋选定）**：`project.yml` bundleIdPrefix me.rrmm→com.douyixia、App PRODUCT_BUNDLE_IDENTIFIER me.rrmm.douduo→com.douyixia.app，测试目标同步 com.douyixia.app.uitests / com.douyixia.app.videofit.tests；`DouDuo.xcodeproj/project.pbxproj` 六处同步（CI 本就 xcodegen 按 project.yml 重生成）；`DouDuo/Info.plist` 本就是 `$(PRODUCT_BUNDLE_IDENTIFIER)` 变量引用，无需改；`scripts/package_unsigned.py` 打包时写死 `CFBundleIdentifier=com.douyixia.app` 防配置漂移，旧注释「bundle id 不动」更新；更新源 `docs/source/douduo.json`、`docs/source/douduo-github.json` 的 bundleIdentifier 同步新 id（源自身 identifier 保持不变，避免订阅端把源当新源重复添加）；QA 脚本 `scripts/capture_duo_regression.py` 模拟器容器查找同步新 id。存储键 douduo_* 与钥匙串 service me.rrmm.douduo.accounts 按要求不变。预览：~/workspace/your_files/douyixia-第二十七轮BundleID预览.png（示意）。新增 `scripts/test_round27_bundle_id.py` 13 项全过，第二十二至二十六轮脚本全过；本地无 Swift 工具链未编译。注意：新 bundle ID 是新 App 身份，装上后与旧版并存、旧数据/登录不迁移，需重新签名安装并重新登录；软件源更新提示将按新 id 识别。
