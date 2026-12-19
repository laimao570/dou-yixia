# dou一下 改动说明（Kai 版）

只保留最新版本 **1.2.5**。命名标准：Release 标题「dou一下 版本号」不带改版次数，包名 `dou-yixia-版本号-unsigned.ipa` 不带 build 号。更新说明按「修复 / 优化 / 新增」分类。

## 1.2.5

### 优化

- **工程改名 dou-yixia**：`DouDuo.xcodeproj`→`dou-yixia.xcodeproj`、源码目录 `DouDuo/`→`dou-yixia/`、target/scheme `DouDuo`→`dou-yixia`（测试 target 同步 `dou-yixiaUITests` / `dou-yixiaVideoFitTests`），`project.yml`（1.2.5 / build 26）、workflow、README、软件源图标路径、脚本与 docs 路径引用全部同步；入口文件 `DouDuoApp.swift`→`DouYixiaApp.swift`。软件功能界面不变。致谢名单里的 DouDuo（参考）保留；存储键、反馈 project 标识不变。
- **图标与说明**：图标恢复正常比例；核心亮点简洁整齐，表格拉宽、上下压缩、可左右横滑；删界面画廊与版本号后轮次；仓库、空间、软件源与软件内只保留最新版本。

### 新增

- **致谢名单**：DouDuo 加入致谢名单，名单内全部只备注「参考」。

新增 `scripts/test_project_rename.py` 15/15；本地无 Swift 工具链未编译。
