import Foundation

/// 双包品牌分流（洋洋 2026-12-22 拍板：一套代码双包）。
/// 同一份源码编两个 target：
/// - maodou（iOS 26+，com.maodou.app，显示名「猫抖」）
/// - maodou-ios15（iOS 15+，com.maodouios15.app，显示名「猫抖 for iOS15」，
///   编译条件 DOU_IOS15；1.4.6 改名猫抖，bundle 与存储键同步更新，旧键迁移见 DDBrandMigration）
///
/// 显示名 / 存储键前缀 / 钥匙串 service / 更新源全部只从这里取，
/// 业务代码里不再写死品牌字面量。版本号双包同号（project.yml 统一维护）。
enum DDBrand {
    #if DOU_IOS15
    static let isIOS15Package = true
    /// 桌面 / 开屏 / 关于页显示名
    static let displayName = "猫抖 for iOS15"
    /// 内部标识：队列名 / 通知名 / URL scheme / 家族列表 id 的前缀
    static let id = "maodouios15"
    /// UserDefaults 存储键前缀（1.4.6 改名，旧键迁移见 DDBrandMigration）
    static let storagePrefix = "maodouios15_"
    static let bundleID = "com.maodouios15.app"
    /// 钥匙串 service（1.4.6 改名，旧 service 迁移见 DDBrandMigration）
    static let keychainService = "com.maodouios15.accounts"
    /// 更新检查读的软件源（与 iOS 26 包同仓不同文件，版本号同号、下载链接各指各的 IPA）
    static let updateSourceFile = "maodou-ios15.json"
    #else
    static let isIOS15Package = false
    static let displayName = "猫抖"
    static let id = "maodou"
    static let storagePrefix = "maodou_"
    static let bundleID = "com.maodou.app"
    static let keychainService = "com.maodou.accounts"
    static let updateSourceFile = "maodou.json"
    #endif

    /// 双包同仓发布：一个 Release 带两个 IPA
    static let repo = "laimao570/maodou"
    static let repoName = "maodou"
    static var repoURL: URL { URL(string: "https://github.com/\(repo)")! }
    static var updatePage: URL { URL(string: "https://github.com/\(repo)/releases/latest")! }
    static var updateSourceURL: URL {
        URL(string: "https://raw.githubusercontent.com/\(repo)/main/docs/source/\(updateSourceFile)")!
    }
    static var userAgent: String { "\(repoName)-iOS" }
    /// App 内深链 scheme（展开标题 / hashtag 等内部跳转，沿用各包旧值）
    static var urlScheme: String { id }

    /// 存储键：DDBrand.key("accounts_v1") → "maodou_accounts_v1" / "maodouios15_accounts_v1"
    static func key(_ suffix: String) -> String { storagePrefix + suffix }
}
